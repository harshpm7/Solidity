// SPDX-License-Identifier: GPL-3.0
pragma solidity 0.6.12;

import "forge-std/Script.sol";
import "../contracts/release/extensions/integration-manager/integrations/adapters/BalancerV2LiquidityAdapter.sol";

contract DeployBalancerV2LiquidityAdapter is Script {
    function run() external {
        vm.startBroadcast();

        BalancerV2LiquidityAdapter adapter = new BalancerV2LiquidityAdapter(
//        address _integrationManager, address _balancerVault, address _balancerMinter, address _balToken
            0xfD5cf8ac31fF56CE6DD585540E87fD9FB5B43100,
            0xbA1333333333a1BA1108E8412f11850A5C319bA9,
            0x1783Cd84b3d01854A96B4eD5843753C2CcbD574A,
            0xb19382073c7A0aDdbb56Ac6AF1808Fa49e377B75
        );

        vm.stopBroadcast();

        console.log("BalancerV2LiquidityAdapter deployed at:", address(adapter));
    }
}