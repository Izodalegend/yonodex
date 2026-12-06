// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.24;

import "forge-std/Test.sol";
import {YonodexOracle, IPyth} from "../src/YonodexOracle.sol";
import {AggregatorV3Interface} from "../src/interfaces/AggregatorV3Interface.sol";

contract MockChainlink is AggregatorV3Interface {
    int256 public price;
    uint256 public updatedAt;
    uint80 public roundID;
    uint80 public answeredInRound;
    uint8 public dec;

    constructor(uint8 _dec) { dec = _dec; }
    
    function setPrice(int256 _price, uint256 _updatedAt) external { 
        price = _price; 
        updatedAt = _updatedAt; 
        roundID = 1; 
        answeredInRound = 1; 
    }
    
    function setRoundData(uint80 _roundID, uint80 _answeredInRound) external {
        roundID = _roundID;
        answeredInRound = _answeredInRound;
    }

    function decimals() external view returns (uint8) { return dec; }
    function description() external pure returns (string memory) { return "Mock"; }
    function version() external pure returns (uint256) { return 1; }
    function getRoundData(uint80) external view returns (uint80, int256, uint256, uint256, uint80) {
        return (roundID, price, updatedAt, updatedAt, answeredInRound);
    }
    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80) {
        return (roundID, price, updatedAt, updatedAt, answeredInRound);
    }
}

contract MockPyth is IPyth {
    Price public mockPrice;
    
    function setPrice(int64 _price, uint64 _conf, int32 _expo, uint256 _publishTime) external {
        mockPrice = Price(_price, _conf, _expo, _publishTime);
    }
    
    function getPriceUnsafe(bytes32) external view returns (Price memory) {
        return mockPrice;
    }
}

contract YonodexOracleTest is Test {
    YonodexOracle oracle;
    MockChainlink clFeed;
    MockPyth pythFeed;

    function setUp() public {
        clFeed = new MockChainlink(8);
        pythFeed = new MockPyth();
        oracle = new YonodexOracle(address(clFeed), address(pythFeed), bytes32("ETH_USD"));
        
        vm.warp(1000000);
    }

    function test_happyPath_normalizesAndAverages() public {
        clFeed.setPrice(2000 * 1e8, block.timestamp);
        pythFeed.setPrice(2000 * 1e6, 10 * 1e6, -6, block.timestamp); // $2000, conf $10

        uint256 price = oracle.getLatestPrice();
        assertEq(price, 2000 * 1e18);
    }

    // ---- Chainlink Failures ----

    function test_revert_staleChainlink() public {
        clFeed.setPrice(2000 * 1e8, block.timestamp - 2 hours);
        pythFeed.setPrice(2000 * 1e6, 10 * 1e6, -6, block.timestamp);

        vm.expectRevert(YonodexOracle.StalePrice.selector);
        oracle.getLatestPrice();
    }

    function test_revert_staleRoundChainlink() public {
        clFeed.setPrice(2000 * 1e8, block.timestamp);
        clFeed.setRoundData(2, 1); // answeredInRound < roundID
        pythFeed.setPrice(2000 * 1e6, 10 * 1e6, -6, block.timestamp);

        vm.expectRevert("Stale Chainlink price");
        oracle.getLatestPrice();
    }

    function test_revert_invalidChainlinkPrice() public {
        clFeed.setPrice(0, block.timestamp);
        pythFeed.setPrice(2000 * 1e6, 10 * 1e6, -6, block.timestamp);

        vm.expectRevert("Invalid Chainlink price");
        oracle.getLatestPrice();
    }

    // ---- Pyth Failures ----

    function test_revert_stalePyth() public {
        clFeed.setPrice(2000 * 1e8, block.timestamp);
        pythFeed.setPrice(2000 * 1e6, 10 * 1e6, -6, block.timestamp - 2 hours);

        vm.expectRevert(YonodexOracle.StalePrice.selector);
        oracle.getLatestPrice();
    }

    function test_revert_invalidPythPrice() public {
        clFeed.setPrice(2000 * 1e8, block.timestamp);
        pythFeed.setPrice(0, 10 * 1e6, -6, block.timestamp);

        vm.expectRevert("Invalid Pyth price");
        oracle.getLatestPrice();
    }

    function test_revert_unstablePythConfidence() public {
        clFeed.setPrice(2000 * 1e8, block.timestamp);
        // Price $2000, conf $100 (5% deviation, exceeds 2% threshold)
        pythFeed.setPrice(2000 * 1e6, 100 * 1e6, -6, block.timestamp);

        vm.expectRevert(YonodexOracle.UnstablePrice.selector);
        oracle.getLatestPrice();
    }

    // ---- Divergence ----

    function test_revert_divergence() public {
        clFeed.setPrice(2000 * 1e8, block.timestamp); // $2000
        pythFeed.setPrice(2050 * 1e6, 10 * 1e6, -6, block.timestamp); // $2050 (2.5% difference)

        vm.expectRevert(abi.encodeWithSelector(YonodexOracle.PriceDivergenceTooHigh.selector, 2000e18, 2050e18));
        oracle.getLatestPrice();
    }

    // ---- Edge Cases ----

    function test_zeroExponentPyth() public {
        clFeed.setPrice(2000 * 1e8, block.timestamp);
        // Expo 0, Price 2000. Normalization should just multiply by 1e18
        pythFeed.setPrice(2000, 10, 0, block.timestamp); 

        uint256 price = oracle.getLatestPrice();
        assertEq(price, 2000 * 1e18);
    }

    function test_positiveExponentPyth() public {
        clFeed.setPrice(2000 * 1e8, block.timestamp);
        // Expo 2 (price * 10^2). Price 20 means 20 * 100 = 2000.
        pythFeed.setPrice(20, 0, 2, block.timestamp);

        uint256 price = oracle.getLatestPrice();
        assertEq(price, 2000 * 1e18);
    }
}