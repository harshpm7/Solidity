// SPDX-License-Identifier: GPL-3.0
pragma solidity 0.8.19;

import "forge-std/Script.sol";
import "../contracts/release/extensions/external-position-manager/external-positions/aave-v3-debt/AaveV3DebtPositionParser.sol";

contract DeployAaveV3DebtPositionParser is Script {
    function run() external {
        vm.startBroadcast();

        AaveV3DebtPositionParser parser = new AaveV3DebtPositionParser(
//        address _addressListRegistry, uint256 _aTokenListId
            0xFF14490455cb10E639ea8CF3Bd10a464bE140A79,
            1
        );

        vm.stopBroadcast();

        console.log("AaveV3DebtPositionParser deployed at:", address(parser));
    }
}