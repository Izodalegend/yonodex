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
        
        // Deploy Token
        tefa = new YonodexToken(owner);
        
        // Mint 10,000 TEFA to Alice for testing
        tefa.mint(alice, 10_000 * 10**18);
        
        // Deploy Voting Escrow
        veTefa = new YonodexVotingEscrow(address(tefa));
        
        vm.stopPrank();
    }

    // ---- Token Tests ----

    function test_max_supply_enforced() public {
        vm.prank(owner);
        // Attempting to mint 101M tokens should revert
        vm.expectRevert(YonodexToken.MaxSupplyExceeded.selector);
        tefa.mint(alice, 101_000_000 * 10**18);
    }

    // ---- Voting Escrow Tests ----

    function test_create_lock_works() public {
        uint256 amount = 1000 * 10**18;
        uint256 unlockTime = block.timestamp + 52 weeks; // 1 year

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
        uint256 unlockTime = block.timestamp + 4 * 365 days; // Max lock (4 years)

        vm.startPrank(alice);
        tefa.approve(address(veTefa), amount);
        veTefa.createLock(amount, unlockTime);
        vm.stopPrank();

        // At 4 years, voting power should equal the locked amount (1000)
        uint256 powerStart = veTefa.balanceOf(alice);
        assertEq(powerStart, amount);

        // Warp 2 years into the future (halfway to unlock)
        vm.warp(block.timestamp + 2 * 365 days);
        
        // Voting power should decay to roughly 50%
        uint256 powerHalfway = veTefa.balanceOf(alice);
        assertApproxEqAbs(powerHalfway, amount / 2, 1e18); // Allow 1 TEFA tolerance
    }

    function test_withdraw_after_lock() public {
        uint256 amount = 1000 * 10**18;
        uint256 unlockTime = block.timestamp + 1 weeks;

        vm.startPrank(alice);
        tefa.approve(address(veTefa), amount);
        veTefa.createLock(amount, unlockTime);

        // Try to withdraw before unlock (should revert)
        vm.expectRevert(YonodexVotingEscrow.InvalidLockTime.selector);
        veTefa.withdraw();

        // Warp past unlock time
        vm.warp(unlockTime + 1);
        
        veTefa.withdraw();
        vm.stopPrank();

        assertEq(tefa.balanceOf(alice), 10_000 * 10**18); // Tokens returned
        assertEq(veTefa.totalLocked(), 0);
    }
}