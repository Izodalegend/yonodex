// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.24;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

// Whitepaper Layer 8, Section 10.1: veTEFA Locking
contract YonodexVotingEscrow is ReentrancyGuard {
    using SafeERC20 for IERC20;

    IERC20 public immutable tefa;
    uint256 public constant MAX_LOCK_TIME = 4 * 365 days; // 4 years
    uint256 public constant MIN_LOCK_TIME = 1 weeks;

    struct LockedBalance {
        int128 amount;
        uint256 end;
    }

    mapping(address => LockedBalance) public locks;
    uint256 public totalLocked;

    event Deposit(address indexed provider, uint256 value, uint256 unlockTime, int128 newAmount);
    event Withdraw(address indexed provider, uint256 value, uint256 timestamp);

    error InvalidLockTime();
    error NoLockFound();

    constructor(address _tefa) {
        tefa = IERC20(_tefa);
    }

    /// @notice Lock TEFA tokens to get voting power.
    function createLock(uint256 amount, uint256 unlockTime) external nonReentrant {
        if (unlockTime < block.timestamp + MIN_LOCK_TIME) revert InvalidLockTime();
        if (unlockTime > block.timestamp + MAX_LOCK_TIME) revert InvalidLockTime();

        LockedBalance storage lock = locks[msg.sender];
        lock.amount += int128(int256(amount));
        lock.end = unlockTime;
        totalLocked += amount;

        tefa.safeTransferFrom(msg.sender, address(this), amount);
        emit Deposit(msg.sender, amount, unlockTime, lock.amount);
    }

    /// @notice Withdraw TEFA tokens after the lock expires.
    function withdraw() external nonReentrant {
        LockedBalance storage lock = locks[msg.sender];
        if (lock.amount == 0) revert NoLockFound();
        if (block.timestamp < lock.end) revert InvalidLockTime();

        uint256 amount = uint256(uint128(lock.amount));
        lock.amount = 0;
        lock.end = 0;
        totalLocked -= amount;

        tefa.safeTransfer(msg.sender, amount);
        emit Withdraw(msg.sender, amount, block.timestamp);
    }

    /// @notice Calculate the current voting power (veTEFA) for an address.
    function balanceOf(address account) external view returns (uint256) {
        LockedBalance memory lock = locks[account];
        if (lock.amount == 0 || block.timestamp >= lock.end) {
            return 0;
        }
        
        uint256 remainingTime = lock.end - block.timestamp;
        // Voting power decays linearly from max lock time
        return (uint256(uint128(lock.amount)) * remainingTime) / MAX_LOCK_TIME;
    }
}