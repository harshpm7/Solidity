// SPDX-License-Identifier: GPL-3.0
pragma solidity 0.8.19;

import "forge-std/Script.sol";
import "../contracts/release/extensions/external-position-manager/external-positions/aave-v3-debt/AaveV3DebtPositionLib.sol";
import {IAaveV3PoolAddressProvider} from "../contracts/external-interfaces/IAaveV3PoolAddressProvider.sol";
import {IAaveV3ProtocolDataProvider} from "../contracts/external-interfaces/IAaveV3ProtocolDataProvider.sol";

contract DeployAaveDebtPosition is Script {
    function run() external {
        vm.startBroadcast();

        AaveV3DebtPositionLib debtposition = new AaveV3DebtPositionLib(
//        IAaveV3ProtocolDataProvider _dataProvider,IAaveV3PoolAddressProvider _lendingPoolAddressProvider,uint16 _referralCode
            IAaveV3ProtocolDataProvider(0x0a16f2FCC0D44FaE41cc54e079281D84A363bECD),
            IAaveV3PoolAddressProvider(0x2f39d218133AFaB8F2B819B1066c7E434Ad94E9e),
            0
        );

        vm.stopBroadcast();

        console.log("Aave V3 Deb Position Lib is deployed at:", address(debtposition));
    }
}