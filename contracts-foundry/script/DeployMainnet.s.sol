// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.24;

import "forge-std/Script.sol";
import {YonodexGuardian} from "../src/YonodexGuardian.sol";
import {YonodexEscrowFactory} from "../src/YonodexEscrowFactory.sol";
import {YonodexRouter} from "../src/YonodexRouter.sol";
import {YonodexHTLC} from "../src/YonodexHTLC.sol";
import {YonodexPaymaster} from "../src/YonodexPaymaster.sol";
import {YonodexOracle} from "../src/YonodexOracle.sol";
import {YonodexToken} from "../src/YonodexToken.sol";
import {YonodexVotingEscrow} from "../src/YonodexVotingEscrow.sol";
import {IEntryPoint} from "account-abstraction/interfaces/IEntryPoint.sol";

contract DeployMainnet is Script {
    // Canonical EIP-4337 EntryPoint (same address on all chains)
    address constant ENTRY_POINT = 0x0000000071727De22E5E9d8BAf0edAc6f37da032;

    // Mainnet Chainlink ETH/USD
    address constant CHAINLINK_ETH_USD = 0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419;
    
    // Mainnet Pyth Contract
    address constant PYTH_CONTRACT = 0x4305FB66699C3B2702D4d05CF36551390A4c69C6;
    
    // Pyth ETH/USD Feed ID
    bytes32 constant PYTH_ETH_USD_ID = 0xff61491a931112ddf1bd8147cd1b641375f79f5825126d665480874634fd0ace;

    function run() external {
        // Safety Check: Ensure we are on Ethereum Mainnet (Chain ID 1)
        require(block.chainid == 1, "Deploy: Not on Ethereum Mainnet. Aborting.");

        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);

        console.log("Starting Yonodex MAINNET Deployment...");
        console.log("Deployer Address:", deployer);
        console.log("Chain ID:", block.chainid);
        console.log("WARNING: This will cost REAL ETH in gas.");

        vm.startBroadcast(deployerPrivateKey);

        // 1. Deploy Core Infrastructure
        YonodexGuardian guardian = new YonodexGuardian(deployer);
        console.log("Guardian deployed at:", address(guardian));

        YonodexEscrowFactory factory = new YonodexEscrowFactory(address(guardian));
        console.log("Factory deployed at:", address(factory));

        YonodexRouter router = new YonodexRouter();
        console.log("Router deployed at:", address(router));

        YonodexHTLC htlc = new YonodexHTLC();
        console.log("HTLC deployed at:", address(htlc));

        YonodexPaymaster paymaster = new YonodexPaymaster(IEntryPoint(ENTRY_POINT), deployer);
        console.log("Paymaster deployed at:", address(paymaster));

        // 2. Deploy Oracle
        YonodexOracle oracle = new YonodexOracle(CHAINLINK_ETH_USD, PYTH_CONTRACT, PYTH_ETH_USD_ID);
        console.log("Oracle deployed at:", address(oracle));

        // 3. Deploy Governance
        YonodexToken token = new YonodexToken(deployer);
        console.log("TEFA Token deployed at:", address(token));

        YonodexVotingEscrow votingEscrow = new YonodexVotingEscrow(address(token));
        console.log("veTEFA Voting Escrow deployed at:", address(votingEscrow));

        vm.stopBroadcast();

        console.log("MAINNET DEPLOYMENT COMPLETE. Verify addresses on Etherscan.");
    }
}