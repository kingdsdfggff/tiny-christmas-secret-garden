// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {SantaVault} from "../SantaVault.sol";
import {MockUSDC} from "./SantaVault.Base.t.sol";

/// @dev Bounded action surface for the invariant fuzzer. Inputs are bounded so that
///      no call is expected to revert (fail_on_revert is enabled on the test contract).
contract SantaVaultHandler is Test {
    SantaVault public vault;
    MockUSDC public usdc;
    address[3] public actors;
    address public funder;
    uint256 public totalFunded;
    uint256 public calls;

    constructor(SantaVault v, MockUSDC t) {
        vault = v;
        usdc = t;
        actors = [makeAddr("a0"), makeAddr("a1"), makeAddr("a2")];
        funder = makeAddr("funder");
        for (uint256 i; i < 3; i++) {
            vm.prank(actors[i]);
            usdc.approve(address(v), type(uint256).max);
        }
        vm.prank(funder);
        usdc.approve(address(v), type(uint256).max);
    }

    function actorAt(uint256 i) external view returns (address) {
        return actors[i];
    }

    function _actor(uint256 seed) internal view returns (address) {
        return actors[seed % 3];
    }

    function stake(uint256 seed, uint256 amount) external {
        address a = _actor(seed);
        amount = bound(amount, 1, 1e12);
        usdc.mint(a, amount);
        vm.prank(a);
        vault.stake(amount);
        calls++;
    }

    function unstake(uint256 seed, uint256 amount) external {
        address a = _actor(seed);
        uint256 bal = vault.balanceOf(a);
        if (bal == 0) return;
        amount = bound(amount, 1, bal);
        vm.prank(a);
        vault.unstake(amount);
        calls++;
    }

    function claim(uint256 seed) external {
        vm.prank(_actor(seed));
        vault.claim();
        calls++;
    }

    function exit(uint256 seed) external {
        vm.prank(_actor(seed));
        vault.exit();
        calls++;
    }

    function fund(uint256 amount) external {
        amount = bound(amount, 7 days, 1e12);
        usdc.mint(funder, amount);
        vm.prank(funder);
        vault.fund(amount);
        totalFunded += amount;
        calls++;
    }

    /// @dev Unsolicited transfers must never be treated as reward funding or break solvency.
    function donate(uint256 amount) external {
        amount = bound(amount, 0, 1e9);
        usdc.mint(address(vault), amount);
    }

    function warp(uint256 dt) external {
        skip(bound(dt, 0, 10 days));
    }
}

/// forge-config: default.invariant.fail_on_revert = true
contract SantaVaultInvariantTest is Test {
    MockUSDC internal usdc;
    SantaVault internal vault;
    SantaVaultHandler internal handler;

    function setUp() public {
        usdc = new MockUSDC();
        vault = new SantaVault(address(usdc));
        handler = new SantaVaultHandler(vault, usdc);
        targetContract(address(handler));
    }

    /// Reward USDC never touches principal: balance covers principal + all reserved rewards.
    function invariant_Solvency_BalanceCoversStakePlusReserved() public view {
        assertGe(usdc.balanceOf(address(vault)), vault.totalStaked() + vault.rewardsReserved());
    }

    function invariant_TotalStakedEqualsSumOfBalances() public view {
        uint256 sum;
        for (uint256 i; i < 3; i++) {
            sum += vault.balanceOf(handler.actorAt(i));
        }
        assertEq(sum, vault.totalStaked());
    }

    function invariant_OutstandingRewardsNeverExceedReserve() public view {
        uint256 sum;
        for (uint256 i; i < 3; i++) {
            address a = handler.actorAt(i);
            sum += vault.earned(a);
        }
        assertLe(sum, vault.rewardsReserved());
    }

    function invariant_TotalClaimsNeverExceedFunding() public view {
        assertLe(vault.rewardsReserved(), handler.totalFunded());
    }
}
