// SPDX-License-Identifier: GPL-3.0
pragma solidity >=0.6.10 < 0.9.0;

import "forge-std/Script.sol";
import "../contracts/release/infrastructure/price-feeds/derivatives/feeds/BalancerV2WeightedPoolPriceFeed.sol";

contract DeployBalancerV2WeightedPoolPriceFeed is Script {
    function run() external {
        vm.startBroadcast();

        address[] memory _poolFactories = new address[](1);
        _poolFactories[0] = 0x7532d5a3bE916e4a4D900240F49F0BABd4FD855C;

        BalancerV2WeightedPoolPriceFeed priceFeed = new BalancerV2WeightedPoolPriceFeed(
//        address _fundDeployer,
//        address _valueInterpreter,
//        address _intermediaryAsset,
//        address _balancerVault,
//        address[] memory _poolFactories
            0xAACA3D4f7D33B3aC0ce7deded9F18bf08a21bA6f,
            0x7ECaA0cB75909153dEdBB85C2972dfe9e63907AA,
            0x7b79995e5f793A07Bc00c21412e50Ecae098E7f9,
            0xbA1333333333a1BA1108E8412f11850A5C319bA9,
            _poolFactories
        );

        vm.stopBroadcast();

        console.log("BalancerV2WeightedPoolPriceFeed.sol deployed at:", address(priceFeed));
    }
}