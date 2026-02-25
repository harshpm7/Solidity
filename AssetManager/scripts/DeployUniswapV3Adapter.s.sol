// SPDX-License-Identifier: GPL-3.0
pragma solidity >=0.6.10 < 0.9.0;

import "forge-std/Script.sol";
import "../contracts/release/extensions/integration-manager/integrations/adapters/UniswapV3Adapter.sol";

contract DeployUniswapV3Adapter is Script {
    function run() external {
        vm.startBroadcast();

        UniswapV3Adapter adapter = new UniswapV3Adapter(
            0x383d6967E9850F5d06922001Ac75dE5bD65C0acF, //Integration Manager
            0x3bFA4769FB09eefC5a80d6E87c3B9C650f7Ae48E //Router
        );

        vm.stopBroadcast();

        console.log("UniswapV3Adapter deployed at:", address(adapter));
    }
}