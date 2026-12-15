// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {SantaVault} from "../SantaVault.sol";
import {SantaVaultTestBase} from "./SantaVault.Base.t.sol";

contract SantaVaultCoreTest is SantaVaultTestBase {
    // ---------------------------------------------------------------- deploy
    function test_Constructor_SetsToken() public view {
        assertEq(address(vault.usdc()), address(usdc));
        assertEq(vault.DURATION(), 7 days);
        assertEq(vault.totalStaked(), 0);
        assertEq(vault.rewardsReserved(), 0);
    }

    function test_Constructor_RevertsOnZeroAddress() public {
        vm.expectRevert(SantaVault.ZeroAddress.selector);
        new SantaVault(address(0));
    }

    // ----------------------------------------------------------------- stake
    function test_Stake_HappyPath() public {
        vm.expectEmit(true, false, false, true, address(vault));
        emit SantaVault.Staked(alice, 1_000e6);
        _stake(alice, 1_000e6);

        assertEq(vault.balanceOf(alice), 1_000e6);
        assertEq(vault.totalStaked(), 1_000e6);
        assertEq(usdc.balanceOf(address(vault)), 1_000e6);
        assertEq(usdc.balanceOf(alice), START_BAL - 1_000e6);
    }

    function test_Stake_RevertsOnZero() public {
        vm.prank(alice);
        vm.expectRevert(SantaVault.ZeroAmount.selector);
        vault.stake(0);
    }

    function test_Stake_RevertsWithoutAllowance() public {
        address carol = makeAddr("carol");
        usdc.mint(carol, 100e6);
        vm.prank(carol);
        vm.expectRevert();
        vault.stake(100e6);
    }

    // --------------------------------------------------------------- unstake
    function test_Unstake_PartialHappyPath() public {
        _stake(alice, 1_000e6);
        vm.expectEmit(true, false, false, true, address(vault));
        emit SantaVault.Unstaked(alice, 400e6);
        _unstake(alice, 400e6);

        assertEq(vault.balanceOf(alice), 600e6);
        assertEq(vault.totalStaked(), 600e6);
        assertEq(usdc.balanceOf(alice), START_BAL - 600e6);
    }

    function test_Unstake_RevertsOnZero() public {
        _stake(alice, 1_000e6);
        vm.prank(alice);
        vm.expectRevert(SantaVault.ZeroAmount.selector);
        vault.unstake(0);
    }

    function test_Unstake_RevertsWhenExceedingStake() public {
        _stake(alice, 1_000e6);
        vm.prank(alice);
        vm.expectRevert(SantaVault.InsufficientStake.selector);
        vault.unstake(1_000e6 + 1);
        // another user's stake is not accessible
        vm.prank(bob);
        vm.expectRevert(SantaVault.InsufficientStake.selector);
        vault.unstake(1);
    }

    function test_Principal_WithdrawableWithZeroRewardFunding() public {
        _stake(alice, 1_000e6);
        _stake(bob, 2_000e6);
        skip(365 days);
        assertEq(vault.earned(alice), 0);
        _unstake(alice, 1_000e6);
        _unstake(bob, 2_000e6);
        assertEq(usdc.balanceOf(alice), START_BAL);
        assertEq(usdc.balanceOf(bob), START_BAL);
        assertEq(usdc.balanceOf(address(vault)), 0);
        _exit(alice); // zero-reward exit must not revert
    }

    function test_Principal_WithdrawableEvenWhenRewardReservesLost() public {
        _stake(alice, 1_000e6);
        _fund(WEEKLY);
        skip(WEEK);
        // simulate the entire reward reserve vanishing from the vault
        usdc.burn(address(vault), WEEKLY);
        _unstake(alice, 1_000e6);
        assertEq(usdc.balanceOf(alice), START_BAL);
    }

    // ----------------------------------------------------------------- claim
    function test_Claim_HappyPath() public {
        _fund(WEEKLY);
        _stake(alice, 1_000e6);
        skip(WEEK);
        assertEq(vault.earned(alice), WEEKLY);

        uint256 before = usdc.balanceOf(alice);
        vm.expectEmit(true, false, false, true, address(vault));
        emit SantaVault.Claimed(alice, WEEKLY);
        _claim(alice);

        assertEq(usdc.balanceOf(alice) - before, WEEKLY);
        assertEq(vault.rewards(alice), 0);
        assertEq(vault.rewardsReserved(), 0);
        assertEq(vault.balanceOf(alice), 1_000e6, "principal untouched");
        assertEq(usdc.balanceOf(address(vault)), 1_000e6);
    }

    function test_Claim_WithNothingEarnedEmitsZeroAndDoesNotRevert() public {
        vm.expectEmit(true, false, false, true, address(vault));
        emit SantaVault.Claimed(alice, 0);
        _claim(alice);
    }

    function test_Claim_PartialStreamIsProportionalToTime() public {
        _fund(WEEKLY);
        _stake(alice, 1_000e6);
        skip(1 days);
        assertEq(vault.earned(alice), 86_400e6);
        _claim(alice);
        assertEq(vault.rewardsReserved(), WEEKLY - 86_400e6);
    }

    // ------------------------------------------------------------------ exit
    function test_Exit_ReturnsPrincipalAndRewards() public {
        _stake(alice, 1_000e6);
        _fund(WEEKLY);
        skip(3 days);
        uint256 before = usdc.balanceOf(alice);

        vm.expectEmit(true, false, false, true, address(vault));
        emit SantaVault.Unstaked(alice, 1_000e6);
        vm.expectEmit(true, false, false, true, address(vault));
        emit SantaVault.Claimed(alice, 259_200e6);
        _exit(alice);

        assertEq(usdc.balanceOf(alice) - before, 1_000e6 + 259_200e6);
        assertEq(vault.balanceOf(alice), 0);
        assertEq(vault.totalStaked(), 0);
        assertEq(vault.rewards(alice), 0);
        assertEq(vault.rewardsReserved(), WEEKLY - 259_200e6);
    }

    function test_Exit_ZeroStakeZeroRewardsDoesNotRevert() public {
        vm.expectEmit(true, false, false, true, address(vault));
        emit SantaVault.Claimed(alice, 0);
        _exit(alice);
    }

    function test_Exit_AfterFullUnstakeStillClaimsRewards() public {
        _stake(alice, 1_000e6);
        _fund(WEEKLY);
        skip(2 days);
        _unstake(alice, 1_000e6);
        uint256 before = usdc.balanceOf(alice);
        _exit(alice);
        assertEq(usdc.balanceOf(alice) - before, 172_800e6);
    }

    // ------------------------------------------------------- zero reverts
    function test_Fund_RevertsOnZero() public {
        vm.prank(funder);
        vm.expectRevert(SantaVault.ZeroAmount.selector);
        vault.fund(0);
    }

    function test_Fund_RevertsWhenRateRoundsToZero() public {
        vm.prank(funder);
        vm.expectRevert(SantaVault.RewardRateTooLow.selector);
        vault.fund(7 days - 1);
    }
}
