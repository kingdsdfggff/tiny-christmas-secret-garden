// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {SantaVault} from "../SantaVault.sol";
import {SantaVaultTestBase} from "./SantaVault.Base.t.sol";

contract SantaVaultStreamsTest is SantaVaultTestBase {
    // ------------------------------------------------------- fund: idle start
    function test_Fund_WhenIdleStartsSevenDayStream() public {
        uint256 t0 = block.timestamp;
        vm.expectEmit(true, false, false, true, address(vault));
        emit SantaVault.Funded(funder, WEEKLY, RATE, t0 + WEEK);
        _fund(WEEKLY);

        assertEq(vault.rewardRate(), RATE);
        assertEq(vault.periodFinish(), t0 + WEEK);
        assertEq(vault.lastUpdateTime(), t0);
        assertEq(vault.rewardsReserved(), WEEKLY);
        assertEq(usdc.balanceOf(address(vault)), WEEKLY);
        assertEq(usdc.balanceOf(funder), START_BAL - WEEKLY);
    }

    function test_Fund_AfterStreamExpiredStartsFreshStream() public {
        _stake(alice, 1_000e6);
        _fund(WEEKLY);
        skip(8 days);
        uint256 t1 = block.timestamp;
        _fund(2 * WEEKLY);
        assertEq(vault.periodFinish(), t1 + WEEK);
        assertEq(vault.rewardRate(), 2 * RATE);
        skip(WEEK);
        assertEq(vault.earned(alice), 3 * WEEKLY);
    }

    // --------------------------------------- fund: running stream, no extend
    function test_Fund_DuringRunningStreamDoesNotExtendDeadline() public {
        _stake(alice, 1_000e6);
        uint256 t0 = block.timestamp;
        _fund(WEEKLY);
        uint256 finish = vault.periodFinish();
        skip(2 days);

        // 5 days remain at 1e6/s = 432_000e6 outstanding; top up the same -> 2e6/s
        vm.expectEmit(true, false, false, true, address(vault));
        emit SantaVault.Funded(funder, 432_000e6, 2 * RATE, finish);
        _fund(432_000e6);

        assertEq(vault.periodFinish(), finish, "deadline unchanged");
        assertEq(finish, t0 + WEEK);
        assertEq(vault.rewardRate(), 2 * RATE, "rate rises");
        assertEq(vault.rewardsReserved(), WEEKLY + 432_000e6);

        skip(5 days);
        assertEq(vault.earned(alice), WEEKLY + 432_000e6, "full funding streamed by old deadline");
        skip(30 days);
        assertEq(vault.earned(alice), WEEKLY + 432_000e6, "no emission after deadline");
    }

    function test_Fund_RepeatedTopUpsNeverMoveDeadline() public {
        _stake(alice, 1_000e6);
        _fund(WEEKLY);
        uint256 finish = vault.periodFinish();
        for (uint256 i; i < 6; i++) {
            skip(1 days);
            _fund(1_000e6);
            assertEq(vault.periodFinish(), finish);
        }
    }

    function test_Fund_TopUpWhileIdleMidStreamKeepsIdleExtensionOnly() public {
        uint256 t0 = block.timestamp;
        _fund(WEEKLY);
        skip(2 days); // nobody staked: stream paused
        _fund(WEEKLY);
        // deadline moved only by the 2 idle days (idle preservation), not by the top-up
        assertEq(vault.periodFinish(), t0 + WEEK + 2 days);
        assertEq(vault.rewardRate(), 2 * RATE);
    }

    // ------------------------------------------------------------- pro rata
    function test_RewardsSplitProRataByTime() public {
        _fund(WEEKLY);
        _stake(alice, 1_000e6);
        skip(1 days);
        _stake(bob, 1_000e6);
        skip(6 days);

        // alice: 1d alone + 6d at half = 86_400e6 + 259_200e6; bob: 259_200e6
        assertApproxEqAbs(vault.earned(alice), 345_600e6, 10);
        assertApproxEqAbs(vault.earned(bob), 259_200e6, 10);
        assertLe(vault.earned(alice) + vault.earned(bob), WEEKLY);
    }

    function test_RewardsSplitProRataByStakeSize() public {
        _fund(WEEKLY);
        _stake(alice, 1_000e6);
        _stake(bob, 3_000e6);
        skip(WEEK);
        assertApproxEqAbs(vault.earned(alice), WEEKLY / 4, 10);
        assertApproxEqAbs(vault.earned(bob), (WEEKLY * 3) / 4, 10);
    }

    // ------------------------------------------------------- idle preservation
    function test_Idle_FundBeforeAnyStakeThenStakeExtendsDeadline() public {
        uint256 t0 = block.timestamp;
        _fund(WEEKLY);
        skip(3 days);
        assertEq(vault.earned(alice), 0);
        _stake(alice, 1_000e6);
        assertEq(vault.periodFinish(), t0 + WEEK + 3 days, "extended by idle time");

        skip(WEEK);
        assertApproxEqAbs(vault.earned(alice), WEEKLY, 10);
        uint256 before = usdc.balanceOf(alice);
        _claim(alice);
        assertApproxEqAbs(usdc.balanceOf(alice) - before, WEEKLY, 10);
        assertLe(vault.rewardsReserved(), 10, "only dust remains");
    }

    function test_Idle_LongerThanStreamStillPaysFullReward() public {
        uint256 t0 = block.timestamp;
        _fund(WEEKLY);
        skip(30 days); // well past the nominal deadline
        _stake(alice, 1_000e6);
        assertEq(vault.periodFinish(), t0 + WEEK + 30 days);
        skip(WEEK);
        assertApproxEqAbs(vault.earned(alice), WEEKLY, 10);
        _claim(alice);
    }

    function test_Idle_StakersLeaveMidStreamAndReturn() public {
        uint256 t0 = block.timestamp;
        _fund(WEEKLY);
        _stake(alice, 1_000e6);
        skip(2 days);
        _exit(alice); // collects 2 days
        assertEq(usdc.balanceOf(alice), START_BAL + 172_800e6);

        skip(10 days); // vault idle, stream paused
        _stake(alice, 1_000e6);
        assertEq(vault.periodFinish(), t0 + WEEK + 10 days);

        skip(5 days);
        assertApproxEqAbs(vault.earned(alice), 432_000e6, 10);
        _exit(alice);
        assertEq(usdc.balanceOf(alice) - START_BAL, WEEKLY - 0, "paid exactly the funded amount in total");
        assertEq(vault.rewardsReserved(), 0);
    }

    // ------------------------------------------- insufficient reserve behaviour
    function test_Claim_RevertsOnlyWhenReservesShort() public {
        _stake(alice, 1_000e6);
        _fund(WEEKLY);
        skip(WEEK);

        // reserves intact -> claim does NOT revert (checked by actually succeeding below)
        usdc.burn(address(vault), 1); // reserves short by 1 base unit
        vm.prank(alice);
        vm.expectRevert(SantaVault.InsufficientRewardFunds.selector);
        vault.claim();

        // principal remains withdrawable while claim is blocked
        _unstake(alice, 1_000e6);

        // reserves restored -> claim now succeeds
        usdc.mint(address(vault), 1);
        uint256 before = usdc.balanceOf(alice);
        _claim(alice);
        assertEq(usdc.balanceOf(alice) - before, WEEKLY);
    }

    function test_Claim_CannotTakeOtherStakersPrincipal() public {
        _stake(alice, 1_000e6);
        _stake(bob, 5_000e6);
        _fund(WEEKLY);
        skip(WEEK);
        // wipe out all reward reserves; bob's and alice's principal remain
        usdc.burn(address(vault), WEEKLY);
        vm.prank(alice);
        vm.expectRevert(SantaVault.InsufficientRewardFunds.selector);
        vault.claim();
        assertEq(usdc.balanceOf(address(vault)), 6_000e6);
    }

    function test_Fund_RevertsIfReservesAlreadyShort() public {
        _stake(alice, 1_000e6);
        _fund(WEEKLY);
        usdc.burn(address(vault), 1);
        vm.prank(funder);
        vm.expectRevert(SantaVault.InsufficientRewardFunds.selector);
        vault.fund(WEEKLY);
    }

    function test_DirectTransferIsNotRewardFunding() public {
        _stake(alice, 1_000e6);
        vm.prank(funder);
        usdc.transfer(address(vault), 1_000e6);
        skip(WEEK);
        assertEq(vault.earned(alice), 0);
        assertEq(vault.rewardsReserved(), 0);
        _exit(alice);
        assertEq(usdc.balanceOf(alice), START_BAL);
    }

    function test_Dust_StaysReservedAndDoesNotBlockPayout() public {
        _stake(alice, 1_000e6);
        _fund(WEEKLY + 5); // 5 base units of rounding dust
        skip(WEEK);
        assertEq(vault.earned(alice), WEEKLY);
        _exit(alice);
        assertEq(vault.rewardsReserved(), 5);
        assertEq(usdc.balanceOf(address(vault)), 5);
    }

    // ----------------------------------------------------------------- spirit
    function test_Spirit_GrowsLinearlyWithStakeTimesTime() public {
        assertEq(vault.spiritOf(alice), 0);
        _stake(alice, 1_000e6);
        skip(100);
        assertEq(vault.spiritOf(alice), 1_000e6 * 100);
        skip(300);
        assertEq(vault.spiritOf(alice), 1_000e6 * 400);

        _stake(alice, 1_000e6); // doubles stake; history is kept
        skip(50);
        assertEq(vault.spiritOf(alice), 1_000e6 * 400 + 2_000e6 * 50);
    }

    function test_Spirit_FreezesAfterFullUnstakeAndIsPerUser() public {
        _stake(alice, 1_000e6);
        skip(100);
        _unstake(alice, 1_000e6);
        uint256 s = vault.spiritOf(alice);
        assertEq(s, 1_000e6 * 100);
        skip(1_000);
        assertEq(vault.spiritOf(alice), s);
        assertEq(vault.spiritOf(bob), 0);
    }
}
