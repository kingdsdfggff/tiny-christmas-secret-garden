// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {SantaVault} from "../SantaVault.sol";
import {SantaVaultTestBase} from "./SantaVault.Base.t.sol";

contract SantaVaultSecurityTest is SantaVaultTestBase {
    // ------------------------------------------------------------ reentrancy
    /// @dev Arms the token so that the vault's next token movement calls back into the vault.
    function _arm(bytes memory data) internal {
        usdc.arm(address(vault), data);
    }

    function _assertReentryBlocked() internal view {
        assertTrue(usdc.hookAttempted(), "hook did not fire");
        assertFalse(usdc.hookSucceeded(), "re-entry succeeded");
        assertEq(bytes4(usdc.hookReturn()), ReentrancyGuard.ReentrancyGuardReentrantCall.selector);
    }

    function _reenterPayloads() internal pure returns (bytes[5] memory p) {
        p[0] = abi.encodeCall(SantaVault.stake, (1));
        p[1] = abi.encodeCall(SantaVault.unstake, (1));
        p[2] = abi.encodeCall(SantaVault.claim, ());
        p[3] = abi.encodeCall(SantaVault.exit, ());
        p[4] = abi.encodeCall(SantaVault.fund, (1e6));
    }

    function _prepRunning() internal {
        _stake(alice, 1_000e6);
        _fund(WEEKLY);
        skip(1 days);
    }

    function testFuzz_Reentrancy_StakeBlocked(uint8 which) public {
        _prepRunning();
        _arm(_reenterPayloads()[which % 5]);
        _stake(bob, 10e6);
        _assertReentryBlocked();
        assertEq(vault.balanceOf(bob), 10e6);
    }

    function testFuzz_Reentrancy_UnstakeBlocked(uint8 which) public {
        _prepRunning();
        _arm(_reenterPayloads()[which % 5]);
        _unstake(alice, 400e6);
        _assertReentryBlocked();
        assertEq(vault.balanceOf(alice), 600e6);
    }

    function testFuzz_Reentrancy_ClaimBlocked(uint8 which) public {
        _prepRunning();
        _arm(_reenterPayloads()[which % 5]);
        _claim(alice);
        _assertReentryBlocked();
        assertEq(vault.rewards(alice), 0);
    }

    function testFuzz_Reentrancy_ExitBlocked(uint8 which) public {
        _prepRunning();
        _arm(_reenterPayloads()[which % 5]);
        _exit(alice);
        _assertReentryBlocked();
        assertEq(vault.balanceOf(alice), 0);
    }

    function testFuzz_Reentrancy_FundBlocked(uint8 which) public {
        _prepRunning();
        _arm(_reenterPayloads()[which % 5]);
        _fund(100e6);
        _assertReentryBlocked();
    }

    // ------------------------------------------------- non-standard token
    function test_Stake_RevertsOnFeeOnTransferToken() public {
        usdc.setFeeBps(100);
        vm.prank(alice);
        vm.expectRevert(SantaVault.UnexpectedTransferAmount.selector);
        vault.stake(1_000e6);
    }

    function test_Fund_RevertsOnFeeOnTransferToken() public {
        usdc.setFeeBps(100);
        vm.prank(funder);
        vm.expectRevert(SantaVault.UnexpectedTransferAmount.selector);
        vault.fund(WEEKLY);
    }

    // ------------------------------------------------------------------ fuzz
    function testFuzz_Fund_DuringRunningStreamNeverMovesDeadline(uint256 a1, uint256 elapsed, uint256 a2) public {
        a1 = bound(a1, 7 days, 1e13);
        a2 = bound(a2, 1, 1e13);
        elapsed = bound(elapsed, 0, WEEK - 1);
        _stake(alice, 1_000e6);
        _fund(a1);
        uint256 finish = vault.periodFinish();
        uint256 oldRate = vault.rewardRate();
        skip(elapsed);
        _fund(a2);
        assertEq(vault.periodFinish(), finish);
        assertGe(vault.rewardRate(), oldRate);
    }

    function testFuzz_Spirit_IsStakeTimesTime(uint256 amount, uint256 t1, uint256 t2) public {
        amount = bound(amount, 1, 1e13);
        t1 = bound(t1, 0, 3650 days);
        t2 = bound(t2, 0, 3650 days);
        _stake(alice, amount);
        skip(t1);
        assertEq(vault.spiritOf(alice), amount * t1);
        skip(t2);
        assertEq(vault.spiritOf(alice), amount * (t1 + t2));
    }

    function testFuzz_FullCycle_ConservesFundsAndSolvent(uint256 a, uint256 b, uint256 f, uint256 t1, uint256 t2)
        public
    {
        a = bound(a, 1e6, 1e12);
        b = bound(b, 1e6, 1e12);
        f = bound(f, 7 days, 1e12);
        t1 = bound(t1, 0, 14 days);
        t2 = bound(t2, 0, 14 days);

        _fund(f);
        _stake(alice, a);
        skip(t1);
        _stake(bob, b);
        skip(t2);
        _fund(f);
        assertGe(usdc.balanceOf(address(vault)), vault.totalStaked() + vault.rewardsReserved());
        skip(8 days); // both streams finished

        _exit(alice);
        _exit(bob);

        uint256 aliceGain = usdc.balanceOf(alice) - START_BAL;
        uint256 bobGain = usdc.balanceOf(bob) - START_BAL;
        assertEq(vault.totalStaked(), 0);
        // everything is either paid out or still reserved; principal fully returned
        assertEq(aliceGain + bobGain + vault.rewardsReserved(), 2 * f);
        assertEq(usdc.balanceOf(address(vault)), vault.rewardsReserved());
    }
}
