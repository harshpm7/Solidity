// SPDX-License-Identifier: MIT
pragma solidity ^0.8.22;

import {Script, console} from "forge-std/Script.sol";
import {InstructionInbox} from "../src/InstructionInbox.sol";
import {ERC1967Proxy} from "../lib/openzeppelin-contracts/contracts/proxy/ERC1967/ERC1967Proxy.sol";

contract DeployInstructionInboxScript is Script {
    InstructionInbox public instructionInbox;
    address integrationManager;
    address trustedBridge;
    address fundDeployer;

    function setUp() public {
        integrationManager = vm.envAddress("INTEGRATION_MANAGER");
        trustedBridge = vm.envAddress("TRUSTED_BRIDGE");
        fundDeployer = vm.envAddress("FUND_DEPLOYER");
    }

    function run() public {
        vm.startBroadcast(vm.envUint("PRIVATE_KEY"));

        instructionInbox = new InstructionInbox();
        console.log("Instruction Inbox Implementation contract Address: ", address(instructionInbox));

        bytes memory initData = abi.encodeWithSelector(
            instructionInbox.initialize.selector, trustedBridge, integrationManager, fundDeployer
        );

        ERC1967Proxy proxy = new ERC1967Proxy(address(instructionInbox), initData);

        console.log("Instruction Inbox Proxy contract Address: ", address(proxy));

        instructionInbox.setSourceChainStatus(0xaa36a7, true);
        instructionInbox.setComptrollerStatus(0x81320EbEa20A397FaFe861dED80FF4f2064E5163, true);

        vm.stopBroadcast();
    }
}
