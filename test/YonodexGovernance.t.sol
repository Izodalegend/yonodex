// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.24;

import "forge-std/Test.sol";
import {YonodexToken} from "../src/YonodexToken.sol";
import {YonodexVotingEscrow} from "../src/YonodexVotingEscrow.sol";

contract YonodexGovernanceTest is Test {
    YonodexToken tefa;
    YonodexVotingEscrow veTefa;

    address owner = address(0xABCD);
    address alice = address(0xB0B);

    function setUp() public {
        vm.startPrank(owner);
        tefa = new YonodexToken(owner);
        tefa.mint(alice, 10_000 * 10**18);
        veTefa = new YonodexVotingEscrow(address(tefa));
        vm.stopPrank();
    }

    // ---- Token Tests ----

    function test_max_supply_enforced() public {
        vm.prank(owner);
        vm.expectRevert(YonodexToken.MaxSupplyExceeded.selector);
        tefa.mint(alice, 101_000_000 * 10**18);
    }

    // ---- Voting Escrow: Happy Path ----

    function test_create_lock_works() public {
        uint256 amount = 1000 * 10**18;
        uint256 unlockTime = block.timestamp + 52 weeks;

        vm.startPrank(alice);
        tefa.approve(address(veTefa), amount);
        veTefa.createLock(amount, unlockTime);
        vm.stopPrank();

        assertEq(veTefa.totalLocked(), amount);
        (int128 lockedAmt, uint256 end) = veTefa.locks(alice);
        assertEq(lockedAmt, int128(int256(amount)));
        assertEq(end, unlockTime);
    }

    function test_linear_decay_works() public {
        uint256 amount = 1000 * 10**18;
        uint256 unlockTime = block.timestamp + 4 * 365 days;

        vm.startPrank(alice);
        tefa.approve(address(veTefa), amount);
        veTefa.createLock(amount, unlockTime);
        vm.stopPrank();

        uint256 powerStart = veTefa.balanceOf(alice);
        assertEq(powerStart, amount);

        vm.warp(block.timestamp + 2 * 365 days);
        
        uint256 powerHalfway = veTefa.balanceOf(alice);
        assertApproxEqAbs(powerHalfway, amount / 2, 1e18);
    }

    function test_withdraw_after_lock() public {
        uint256 amount = 1000 * 10**18;
        uint256 unlockTime = block.timestamp + 1 weeks;

        vm.startPrank(alice);
        tefa.approve(address(veTefa), amount);
        veTefa.createLock(amount, unlockTime);

        vm.expectRevert(YonodexVotingEscrow.InvalidLockTime.selector);
        veTefa.withdraw();

        vm.warp(unlockTime + 1);
        veTefa.withdraw();
        vm.stopPrank();

        assertEq(tefa.balanceOf(alice), 10_000 * 10**18);
        assertEq(veTefa.totalLocked(), 0);
    }

    // ---- Voting Escrow: Branch Coverage Additions ----

    function test_revert_lock_too_short() public {
        uint256 amount = 1000 * 10**18;
        uint256 unlockTime = block.timestamp + 1 days; // MIN is 1 week

        vm.startPrank(alice);
        tefa.approve(address(veTefa), amount);
        vm.expectRevert(YonodexVotingEscrow.InvalidLockTime.selector);
        veTefa.createLock(amount, unlockTime);
        vm.stopPrank();
    }

    function test_revert_lock_too_long() public {
        uint256 amount = 1000 * 10**18;
        uint256 unlockTime = block.timestamp + 5 * 365 days; // MAX is 4 years

        vm.startPrank(alice);
        tefa.approve(address(veTefa), amount);
        vm.expectRevert(YonodexVotingEscrow.InvalidLockTime.selector);
        veTefa.createLock(amount, unlockTime);
        vm.stopPrank();
    }

    function test_balanceOf_no_lock_returns_zero() public view {
        assertEq(veTefa.balanceOf(alice), 0);
    }

    function test_balanceOf_expired_lock_returns_zero() public {
        uint256 amount = 1000 * 10**18;
        uint256 unlockTime = block.timestamp + 1 weeks;

        vm.startPrank(alice);
        tefa.approve(address(veTefa), amount);
        veTefa.createLock(amount, unlockTime);
        vm.stopPrank();

        // Warp past the unlock time
        vm.warp(unlockTime + 1);
        
        assertEq(veTefa.balanceOf(alice), 0);
    }

    function test_revert_withdraw_no_lock() public {
        vm.prank(alice);
        vm.expectRevert(YonodexVotingEscrow.NoLockFound.selector);
        veTefa.withdraw();
    }
}