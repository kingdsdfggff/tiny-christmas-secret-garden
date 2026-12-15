// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";

/// @title SantaVault
/// @notice Ownerless USDC staking with seven-day rewards and non-transferable spirit points.
/// @dev Intended for standard, non-rebasing, six-decimal USDC. No admin, rescue, or upgrade path.
///      Token-issuer restrictions can still prevent USDC transfers. All amounts use USDC base units.
contract SantaVault is ReentrancyGuard {
    using SafeERC20 for IERC20;

    uint256 public constant DURATION = 7 days;
    uint256 private constant PRECISION = 1e18;

    IERC20 public immutable usdc;
    uint256 public totalStaked;
    uint256 public rewardRate;
    uint256 public periodFinish;
    uint256 public lastUpdateTime;
    uint256 public rewardPerTokenStored;

    /// @notice All funded rewards minus claims, including future rewards and rounding dust.
    /// @dev Never includes stake or unsolicited transfers; dust cannot be withdrawn or rescheduled.
    uint256 public rewardsReserved;
    mapping(address => uint256) public balanceOf;
    mapping(address => uint256) public rewards;
    mapping(address => uint256) public userRewardPerTokenPaid;
    mapping(address => uint256) public lastSpiritUpdate;
    mapping(address => uint256) private _spirit;

    error ZeroAddress();
    error ZeroAmount();
    error InsufficientStake();
    error RewardRateTooLow();
    error UnexpectedTransferAmount();
    error InsufficientRewardFunds();

    event Staked(address indexed user, uint256 amount);
    event Unstaked(address indexed user, uint256 amount);
    event Claimed(address indexed user, uint256 amount);
    event Funded(address indexed funder, uint256 amount, uint256 rewardRate, uint256 periodFinish);

    /// @param usdc_ USDC ERC-20 address, supplied explicitly rather than hardcoded.
    constructor(address usdc_) {
        if (usdc_ == address(0)) revert ZeroAddress();
        usdc = IERC20(usdc_);
    }

    /// @notice Stake USDC after approving this vault; there is no lock period.
    function stake(uint256 amount) external nonReentrant {
        if (amount == 0) revert ZeroAmount();
        _updateReward(msg.sender);
        _pull(amount);
        balanceOf[msg.sender] += amount;
        totalStaked += amount;
        emit Staked(msg.sender, amount);
    }

    /// @notice Withdraw principal without claiming or depending on reward-pool liquidity.
    function unstake(uint256 amount) external nonReentrant {
        if (amount == 0) revert ZeroAmount();
        if (amount > balanceOf[msg.sender]) revert InsufficientStake();
        _updateReward(msg.sender);
        _unstake(msg.sender, amount);
    }

    /// @notice Claim accrued USDC rewards, including after withdrawing all principal.
    function claim() external nonReentrant {
        _updateReward(msg.sender);
        _claim(msg.sender);
    }

    /// @notice Withdraw all principal and claim rewards atomically; zero stake is permitted.
    /// @dev Use unstake separately if token restrictions prevent a reward payment.
    function exit() external nonReentrant {
        _updateReward(msg.sender);
        uint256 amount = balanceOf[msg.sender];
        if (amount != 0) _unstake(msg.sender, amount);
        _claim(msg.sender);
    }

    /// @notice Anyone may add rewards. An idle vault starts a seven-day stream; a running stream
    ///         absorbs the top-up over its remaining time, so its deadline can never be postponed.
    /// @dev Integer division dust stays reserved; direct transfers do not fund a schedule.
    function fund(uint256 amount) external nonReentrant {
        if (amount == 0) revert ZeroAmount();
        _updateReward(address(0));
        uint256 remaining = block.timestamp < periodFinish ? periodFinish - block.timestamp : 0;
        uint256 newRate;
        uint256 newFinish;
        if (remaining == 0) {
            newRate = amount / DURATION;
            newFinish = block.timestamp + DURATION;
        } else {
            newRate = (amount + remaining * rewardRate) / remaining;
            newFinish = periodFinish;
        }
        if (newRate == 0) revert RewardRateTooLow();

        _pull(amount);
        rewardsReserved += amount;
        if (usdc.balanceOf(address(this)) < totalStaked + rewardsReserved) {
            revert InsufficientRewardFunds();
        }
        rewardRate = newRate;
        lastUpdateTime = block.timestamp;
        periodFinish = newFinish;
        emit Funded(msg.sender, amount, newRate, periodFinish);
    }

    /// @notice Applicable reward timestamp, accounting for a running schedule paused while empty.
    /// @dev periodFinish itself is extended lazily on the next state-changing call.
    function lastTimeRewardApplicable() public view returns (uint256) {
        if (totalStaked == 0 && lastUpdateTime < periodFinish) return block.timestamp;
        return Math.min(block.timestamp, periodFinish);
    }

    /// @notice Cumulative reward per staked USDC base unit, scaled by 1e18.
    function rewardPerToken() public view returns (uint256) {
        if (totalStaked == 0) return rewardPerTokenStored;
        uint256 streamed = (lastTimeRewardApplicable() - lastUpdateTime) * rewardRate;
        return rewardPerTokenStored + Math.mulDiv(streamed, PRECISION, totalStaked);
    }

    /// @notice Claimable USDC rewards for an account, rounded down to base units.
    function earned(address account) public view returns (uint256) {
        return rewards[account] + Math.mulDiv(
            balanceOf[account], rewardPerToken() - userRewardPerTokenPaid[account], PRECISION
        );
    }

    /// @notice Lifetime loyalty in USDC-base-unit-seconds; confers no on-chain rights.
    function spiritOf(address account) public view returns (uint256) {
        return _spirit[account] + balanceOf[account] * (block.timestamp - lastSpiritUpdate[account]);
    }

    function _updateReward(address account) private {
        if (totalStaked == 0) {
            // Preserve ALL idle time, even if the unextended deadline has already passed.
            if (lastUpdateTime < periodFinish) {
                periodFinish += block.timestamp - lastUpdateTime;
                lastUpdateTime = block.timestamp;
            }
        } else {
            rewardPerTokenStored = rewardPerToken();
            lastUpdateTime = lastTimeRewardApplicable();
        }
        if (account != address(0)) {
            rewards[account] = earned(account);
            userRewardPerTokenPaid[account] = rewardPerTokenStored;
            _spirit[account] = spiritOf(account);
            lastSpiritUpdate[account] = block.timestamp;
        }
    }

    function _unstake(address account, uint256 amount) private {
        balanceOf[account] -= amount;
        totalStaked -= amount;
        usdc.safeTransfer(account, amount);
        emit Unstaked(account, amount);
    }

    function _claim(address account) private {
        uint256 amount = rewards[account];
        if (amount != 0) {
            // A claim can consume only tracked funding, never any staker's principal.
            if (amount > rewardsReserved || usdc.balanceOf(address(this)) < totalStaked + amount) {
                revert InsufficientRewardFunds();
            }
            rewards[account] = 0;
            rewardsReserved -= amount;
            usdc.safeTransfer(account, amount);
        }
        emit Claimed(account, amount);
    }

    function _pull(uint256 amount) private {
        uint256 beforeBalance = usdc.balanceOf(address(this));
        usdc.safeTransferFrom(msg.sender, address(this), amount);
        if (usdc.balanceOf(address(this)) != beforeBalance + amount) {
            revert UnexpectedTransferAmount();
        }
    }
}
