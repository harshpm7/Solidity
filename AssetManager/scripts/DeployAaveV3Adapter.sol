// SPDX-License-Identifier: GPL-3.0
pragma solidity 0.6.12;

import "forge-std/Script.sol";
import "../contracts/release/extensions/integration-manager/integrations/adapters/AaveV3Adapter.sol";

contract DeployAaveV3Adapter is Script {
    function run() external {
        vm.startBroadcast();

        AaveV3Adapter adapter = new AaveV3Adapter(
//        address _integrationManager, address _addressListRegistry,uint256 _aTokenListId, address _pool,uint16 _referralCode
            0x42C82E9e4124E4F7f24c8B6FF9a48bC9b7BFD596,
            0xFF14490455cb10E639ea8CF3Bd10a464bE140A79,
            1,
            0x6Ae43d3271ff6888e7Fc43Fd7321a503ff738951,
            0
        );

        vm.stopBroadcast();

        console.log("Aave V3 Adapter deployed at:", address(adapter));
    }
}