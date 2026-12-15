// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {SantaVault} from "../SantaVault.sol";

/// @dev 6-decimal USDC-like mock with test-only knobs: burn (simulate lost reserves),
///      transfer fee (non-standard token) and a one-shot re-entrancy hook.
contract MockUSDC is ERC20 {
    uint256 public feeBps;
    address public hookTarget;
    bytes public hookData;
    bool public hookAttempted;
    bool public hookSucceeded;
    bytes public hookReturn;
    bool private _busy;

    constructor() ERC20("Mock USDC", "mUSDC") {}

    function decimals() public pure override returns (uint8) {
        return 6;
    }

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }

    function burn(address from, uint256 amount) external {
        _burn(from, amount);
    }

    function setFeeBps(uint256 bps) external {
        feeBps = bps;
    }

    function arm(address target, bytes calldata data) external {
        hookTarget = target;
        hookData = data;
        hookAttempted = false;
        hookSucceeded = false;
    }

    function _update(address from, address to, uint256 value) internal override {
        if (hookTarget != address(0) && !_busy) {
            _busy = true;
            address t = hookTarget;
            hookTarget = address(0);
            (bool ok, bytes memory ret) = t.call(hookData);
            hookAttempted = true;
            hookSucceeded = ok;
            hookReturn = ret;
            _busy = false;
        }
        if (feeBps != 0 && from != address(0) && to != address(0)) {
            uint256 fee = (value * feeBps) / 10_000;
            super._update(from, to, value - fee);
            if (fee != 0) super._update(from, address(0), fee);
        } else {
            super._update(from, to, value);
        }
    }
}

abstract contract SantaVaultTestBase is Test {
    MockUSDC internal usdc;
    SantaVault internal vault;

    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");
    address internal funder = makeAddr("funder");

    uint256 internal constant WEEK = 7 days;
    /// @dev 604_800e6 over 7 days == exactly 1e6 base units / second.
    uint256 internal constant WEEKLY = 604_800e6;
    uint256 internal constant RATE = 1e6;
    uint256 internal constant START_BAL = 1e15;

    function setUp() public virtual {
        usdc = new MockUSDC();
        vault = new SantaVault(address(usdc));
        address[3] memory users = [alice, bob, funder];
        for (uint256 i; i < users.length; i++) {
            usdc.mint(users[i], START_BAL);
            vm.prank(users[i]);
            usdc.approve(address(vault), type(uint256).max);
        }
    }

    function _stake(address who, uint256 amt) internal {
        vm.prank(who);
        vault.stake(amt);
    }

    function _unstake(address who, uint256 amt) internal {
        vm.prank(who);
        vault.unstake(amt);
    }

    function _claim(address who) internal {
        vm.prank(who);
        vault.claim();
    }

    function _exit(address who) internal {
        vm.prank(who);
        vault.exit();
    }

    function _fund(uint256 amt) internal {
        vm.prank(funder);
        vault.fund(amt);
    }
}
