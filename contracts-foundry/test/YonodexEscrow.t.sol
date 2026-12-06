// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.24;

import "forge-std/Test.sol";
import {YonodexEscrow} from "../src/YonodexEscrow.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

contract MockERC20 is ERC20 {
    constructor(string memory name, string memory symbol) ERC20(name, symbol) {}
    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}

contract YonodexEscrowTest is Test {
    YonodexEscrow escrow;
    MockERC20 tokenBuyer;
    MockERC20 tokenSeller;

    uint256 buyerKey = 0xA11CE;
    uint256 sellerKey = 0xB0B;
    address buyer;
    address seller;
    address stranger = address(0xDEAD);

    uint256 amountBuyer = 1000e18;
    uint256 amountSeller = 2000e18;
    uint256 deadline;

    bytes32 constant SETTLE_TYPEHASH = keccak256(
        "Settle(address buyer,address seller,address tokenBuyer,address tokenSeller,uint256 amountBuyer,uint256 amountSeller,uint256 deadline,uint256 nonce)"
    );
    bytes32 constant CANCEL_TYPEHASH = keccak256(
        "Cancel(address buyer,address seller,address tokenBuyer,address tokenSeller,uint256 amountBuyer,uint256 amountSeller,uint256 deadline,uint256 nonce)"
    );

    function setUp() public {
        buyer = vm.addr(buyerKey);
        seller = vm.addr(sellerKey);

        tokenBuyer = new MockERC20("Token Buyer", "TKB");
        tokenSeller = new MockERC20("Token Seller", "TKS");

        tokenBuyer.mint(buyer, amountBuyer * 10);
        tokenSeller.mint(seller, amountSeller * 10);

        deadline = block.timestamp + 1 hours;

        escrow = new YonodexEscrow(
            buyer,
            seller,
            address(tokenBuyer),
            address(tokenSeller),
            amountBuyer,
            amountSeller,
            deadline,
            address(0)
        );

        vm.prank(buyer);
        tokenBuyer.approve(address(escrow), type(uint256).max);

        vm.prank(seller);
        tokenSeller.approve(address(escrow), type(uint256).max);
    }

    // ---- Constructor ----
    function test_constructor_sets_immutables() public view {
        assertEq(escrow.buyer(), buyer);
        assertEq(escrow.seller(), seller);
        assertEq(escrow.tokenBuyer(), address(tokenBuyer));
        assertEq(escrow.tokenSeller(), address(tokenSeller));
        assertEq(escrow.amountBuyer(), amountBuyer);
        assertEq(escrow.amountSeller(), amountSeller);
        assertEq(escrow.deadline(), deadline);
    }

    function test_constructor_reverts_zero_buyer() public {
        vm.expectRevert("escrow: buyer zero");
        new YonodexEscrow(address(0), seller, address(tokenBuyer), address(tokenSeller), amountBuyer, amountSeller, deadline, address(0));
    }

    function test_constructor_reverts_same_party() public {
        vm.expectRevert("escrow: same party");
        new YonodexEscrow(buyer, buyer, address(tokenBuyer), address(tokenSeller), amountBuyer, amountSeller, deadline, address(0));
    }

    function test_constructor_reverts_deadline_too_soon() public {
        vm.expectRevert("escrow: deadline too soon");
        new YonodexEscrow(buyer, seller, address(tokenBuyer), address(tokenSeller), amountBuyer, amountSeller, block.timestamp + 10 minutes, address(0));
    }

    function test_constructor_reverts_deadline_too_far() public {
        vm.expectRevert("escrow: deadline too far");
        new YonodexEscrow(buyer, seller, address(tokenBuyer), address(tokenSeller), amountBuyer, amountSeller, block.timestamp + 15 days, address(0));
    }

    // ---- Deposit ----
    function test_deposit_buyer_works() public {
        vm.prank(buyer);
        escrow.deposit();
        assertEq(escrow.depositedByBuyer(), amountBuyer);
        assertEq(tokenBuyer.balanceOf(address(escrow)), amountBuyer);
    }

    function test_deposit_seller_works() public {
        vm.prank(seller);
        escrow.deposit();
        assertEq(escrow.depositedBySeller(), amountSeller);
        assertEq(tokenSeller.balanceOf(address(escrow)), amountSeller);
    }

    function test_deposit_both_funded() public {
        vm.prank(buyer);
        escrow.deposit();
        vm.prank(seller);
        escrow.deposit();
        assertEq(escrow.depositedByBuyer(), amountBuyer);
        assertEq(escrow.depositedBySeller(), amountSeller);
    }

    function test_deposit_double_reverts() public {
        vm.startPrank(buyer);
        escrow.deposit();
        vm.expectRevert("escrow: buyer already deposited");
        escrow.deposit();
        vm.stopPrank();
    }

    function test_deposit_nonparty_reverts() public {
        vm.prank(stranger);
        vm.expectRevert("escrow: not a party");
        escrow.deposit();
    }

    // ---- Settle ----
    function _signSettle(uint256 key) internal view returns (bytes memory) {
        bytes32 digest = keccak256(abi.encode(
            SETTLE_TYPEHASH,
            buyer, seller, address(tokenBuyer), address(tokenSeller),
            amountBuyer, amountSeller, deadline, uint256(0)
        ));
        bytes32 ethSigned = keccak256(abi.encodePacked("\x19\x01", escrow.DOMAIN_SEPARATOR(), digest));
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(key, ethSigned);
        return abi.encodePacked(r, s, v);
    }

    function test_settle_works() public {
        vm.prank(buyer); escrow.deposit();
        vm.prank(seller); escrow.deposit();

        bytes memory buyerSig = _signSettle(buyerKey);
        bytes memory sellerSig = _signSettle(sellerKey);

        escrow.settle(buyerSig, sellerSig);

        assertTrue(escrow.settled());
        assertEq(tokenSeller.balanceOf(buyer), amountSeller);
        assertEq(tokenBuyer.balanceOf(seller), amountBuyer);
        assertEq(tokenBuyer.balanceOf(address(escrow)), 0);
        assertEq(tokenSeller.balanceOf(address(escrow)), 0);
    }
    
    function test_settle_before_funded_reverts() public {
         vm.prank(buyer); escrow.deposit();
         bytes memory buyerSig = _signSettle(buyerKey);
         bytes memory sellerSig = _signSettle(sellerKey);
         vm.expectRevert("escrow: not funded");
         escrow.settle(buyerSig, sellerSig);
    }

    function test_settle_twice_reverts() public {
        vm.prank(buyer); escrow.deposit();
        vm.prank(seller); escrow.deposit();
        bytes memory buyerSig = _signSettle(buyerKey);
        bytes memory sellerSig = _signSettle(sellerKey);
        escrow.settle(buyerSig, sellerSig);
        vm.expectRevert("escrow: finalized");
        escrow.settle(buyerSig, sellerSig);
    }

    function test_settle_bad_buyer_sig_reverts() public {
        vm.prank(buyer); escrow.deposit();
        vm.prank(seller); escrow.deposit();
        bytes memory buyerSig = _signSettle(sellerKey);
        bytes memory sellerSig = _signSettle(sellerKey);
        vm.expectRevert("escrow: bad signature");
        escrow.settle(buyerSig, sellerSig);
    }

    function test_settle_bad_seller_sig_reverts() public {
        vm.prank(buyer); escrow.deposit();
        vm.prank(seller); escrow.deposit();
        bytes memory buyerSig = _signSettle(buyerKey);
        bytes memory sellerSig = _signSettle(buyerKey);
        vm.expectRevert("escrow: bad signature");
        escrow.settle(buyerSig, sellerSig);
    }

    function test_signature_from_other_escrow_rejected() public {
        YonodexEscrow otherEscrow = new YonodexEscrow(buyer, seller, address(tokenBuyer), address(tokenSeller), amountBuyer, amountSeller, deadline, address(0));
        vm.prank(buyer); escrow.deposit();
        vm.prank(seller); escrow.deposit();

        bytes32 digest = keccak256(abi.encode(
            SETTLE_TYPEHASH,
            buyer, seller, address(tokenBuyer), address(tokenSeller),
            amountBuyer, amountSeller, deadline, uint256(0)
        ));
        bytes32 ethSigned = keccak256(abi.encodePacked("\x19\x01", otherEscrow.DOMAIN_SEPARATOR(), digest));
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(buyerKey, ethSigned);
        bytes memory buyerSig = abi.encodePacked(r, s, v);
        
        (v, r, s) = vm.sign(sellerKey, ethSigned);
        bytes memory sellerSig = abi.encodePacked(r, s, v);

        vm.expectRevert("escrow: bad signature");
        escrow.settle(buyerSig, sellerSig);
    }

    // ---- Cancel ----
    function _signCancel(uint256 key) internal view returns (bytes memory) {
        bytes32 digest = keccak256(abi.encode(
            CANCEL_TYPEHASH,
            buyer, seller, address(tokenBuyer), address(tokenSeller),
            amountBuyer, amountSeller, deadline, uint256(0)
        ));
        bytes32 ethSigned = keccak256(abi.encodePacked("\x19\x01", escrow.DOMAIN_SEPARATOR(), digest));
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(key, ethSigned);
        return abi.encodePacked(r, s, v);
    }

    function test_cancel_returns_deposits() public {
        vm.prank(buyer); escrow.deposit();
        vm.prank(seller); escrow.deposit();

        bytes memory buyerSig = _signCancel(buyerKey);
        bytes memory sellerSig = _signCancel(sellerKey);

        escrow.cancel(buyerSig, sellerSig);

        assertTrue(escrow.cancelled());
        assertEq(tokenBuyer.balanceOf(buyer), amountBuyer * 10);
        assertEq(tokenSeller.balanceOf(seller), amountSeller * 10);
    }
    
    function test_cancel_bad_sig_reverts() public {
        vm.prank(buyer); escrow.deposit();
        bytes memory badSig = abi.encodePacked(bytes32(uint256(1)), bytes32(uint256(2)), uint8(27));
        vm.expectRevert("escrow: bad signature");
        escrow.cancel(badSig, badSig);
    }

    function test_cancel_then_settle_reverts() public {
        vm.prank(buyer); escrow.deposit();
        vm.prank(seller); escrow.deposit();
        bytes memory cancelBuyer = _signCancel(buyerKey);
        bytes memory cancelSeller = _signCancel(sellerKey);
        escrow.cancel(cancelBuyer, cancelSeller);
        
        bytes memory settleBuyer = _signSettle(buyerKey);
        bytes memory settleSeller = _signSettle(sellerKey);
        
        vm.expectRevert("escrow: finalized");
        escrow.settle(settleBuyer, settleSeller);
    }

    // ---- Refund ----
    function test_refund_before_deadline_reverts() public {
        vm.prank(buyer); escrow.deposit();
        vm.expectRevert("escrow: not expired");
        escrow.refund();
    }

    function test_refund_after_deadline() public {
        vm.prank(buyer); escrow.deposit();
        vm.prank(seller); escrow.deposit();

        vm.warp(deadline + 1);

        escrow.refund();

        assertEq(tokenBuyer.balanceOf(buyer), amountBuyer * 10);
        assertEq(tokenSeller.balanceOf(seller), amountSeller * 10);
    }

    function test_refund_callable_by_anyone() public {
        vm.prank(buyer); escrow.deposit();
        vm.warp(deadline + 1);
        
        vm.prank(stranger);
        escrow.refund();
        assertEq(tokenBuyer.balanceOf(buyer), amountBuyer * 10);
    }

    function test_refund_only_buyer_deposited() public {
        vm.prank(buyer); escrow.deposit();
        vm.warp(deadline + 1);
        escrow.refund();
        assertEq(tokenBuyer.balanceOf(buyer), amountBuyer * 10);
        assertEq(tokenSeller.balanceOf(seller), amountSeller * 10);
    }

    function test_refund_only_seller_deposited() public {
        vm.prank(seller); escrow.deposit();
        vm.warp(deadline + 1);
        escrow.refund();
        assertEq(tokenBuyer.balanceOf(buyer), amountBuyer * 10);
        assertEq(tokenSeller.balanceOf(seller), amountSeller * 10);
    }

    // ---- Partial Refund ----
    function test_refundPartial_buyer() public {
        vm.prank(buyer); escrow.deposit();
        vm.prank(buyer); escrow.refundPartial();
        assertEq(escrow.depositedByBuyer(), 0);
        assertEq(tokenBuyer.balanceOf(buyer), amountBuyer * 10);
    }

    function test_refundPartial_seller() public {
        vm.prank(seller); escrow.deposit();
        vm.prank(seller); escrow.refundPartial();
        assertEq(escrow.depositedBySeller(), 0);
        assertEq(tokenSeller.balanceOf(seller), amountSeller * 10);
    }

    function test_refundPartial_nonparty_reverts() public {
        vm.prank(buyer); escrow.deposit();
        vm.prank(stranger);
        vm.expectRevert("escrow: not a party");
        escrow.refundPartial();
    }

    function test_refundPartial_when_funded_reverts() public {
        vm.prank(buyer); escrow.deposit();
        vm.prank(seller); escrow.deposit();

        vm.prank(buyer);
        vm.expectRevert("escrow: both funded, use cancel/settle/refund");
        escrow.refundPartial();
    }
}