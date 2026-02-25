// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.13;

import {Script, console} from "forge-std/Script.sol";
import {BridgeManager} from "../src/BridgeManager.sol";

contract BridgeManagerScript is Script {
    BridgeManager public bridgeManager;
    uint8 public CHAIN_ID;

    function setUp(uint8 _chainId) public {
        CHAIN_ID = _chainId;
    }

    function run() public {
        vm.startBroadcast();

        bridgeManager = new BridgeManager(vm.envAddress("HYPERNOVA_BRIDGE_ADDRESS"), CHAIN_ID);

        vm.stopBroadcast();

        console.log("Bridge Manager is deployed at:", address(bridgeManager));
    }
}
