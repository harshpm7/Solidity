// SPDX-License-Identifier: GPL-3.0
pragma solidity >=0.6.10 < 0.9.0;

import "forge-std/Script.sol";

import {Dispatcher} from "../contracts/persistent/dispatcher/Dispatcher.sol";
import {FundDeployer} from "../contracts/release/core/fund-deployer/FundDeployer.sol";
import {GasRelayPaymasterLib} from "../contracts/release/infrastructure/gas-relayer/GasRelayPaymasterLib.sol";
import {GasRelayPaymasterFactory} from "../contracts/release/infrastructure/gas-relayer/GasRelayPaymasterFactory.sol";
import {PolicyManager} from "../contracts/release/extensions/policy-manager/PolicyManager.sol";
import {ExternalPositionFactory} from "../contracts/persistent/external-positions/ExternalPositionFactory.sol";
import {ExternalPositionManager} from "../contracts/release/extensions/external-position-manager/ExternalPositionManager.sol";
import {ProtocolFeeReserveLib} from "../contracts/persistent/protocol-fee-reserve/ProtocolFeeReserveLib.sol";
import {ProtocolFeeTracker} from "../contracts/release/infrastructure/protocol-fees/ProtocolFeeTracker.sol";
import {VaultLib} from "../contracts/release/core/fund/vault/VaultLib.sol";
import {ValueInterpreter} from "../contracts/release/infrastructure/value-interpreter/ValueInterpreter.sol";
import {FeeManager} from "../contracts/release/extensions/fee-manager/FeeManager.sol";
import {IntegrationManager} from "../contracts/release/extensions/integration-manager/IntegrationManager.sol";
import {ComptrollerLib} from "../contracts/release/core/fund/comptroller/ComptrollerLib.sol";
import {MinMaxInvestmentPolicy} from "../contracts/release/extensions/policy-manager/policies/new-shareholders/MinMaxInvestmentPolicy.sol";
import {AddressListRegistry} from "../contracts/persistent/address-list-registry/AddressListRegistry.sol";
import {CumulativeSlippageTolerancePolicy} from "../contracts/release/extensions/policy-manager/policies/asset-managers/CumulativeSlippageTolerancePolicy.sol";
import {ManagementFee} from "../contracts/release/extensions/fee-manager/fees/ManagementFee.sol";
import {PerformanceFee} from "../contracts/release/extensions/fee-manager/fees/PerformanceFee.sol";

contract DeployScript is Script {

    address WETHToken;
    address relayHub;
    address forwarder;
    address MLNToken;
    address MLNBurner;
    uint256 depositCoolDown;
    uint256 depositMaxTotal;
    uint256 relayFeeMaxBase;
    uint256 relayFeeMaxPercent;
    uint256 positionsLimit;
    uint256 staleRateThreshold;
    uint256 bypassableAdaptersListId;
    uint256 tolerancePeriodDuration;
    uint256 pricelessAssetBypassTimelock;
    uint256 pricelessAssetBypassTimeLimit;

    // Struct to store deployed contract addresses
    struct DeployedCoreContracts {
        address dispatcher;
        address gasRelayPayMasterLib;
        address gasRelayPayMasterFactory;
        address fundDeployer;
        address policyManager;
    }

    struct DeployedExtensionContracts{
        address externalPositionFactory;
        address externalPositionManager;
        address protocolFeeReserveLib;
        address protocolFeeTracker;
        address vaultLib;
        address valueInterpreter;
        address feeManager;
        address integrationManager;
        address comptrollerLib;
        address addressListRegistry;
    }

    struct DeployedPoliciesAndFeesContracts {
        address minMaxInvestmentPolicy;
        address cumulativeSlippageTolerancePolicy;
        address managementFee;
        address performanceFee;
    }

    DeployedCoreContracts private deployedCoreContracts;
    DeployedExtensionContracts private deployedExtensionContracts;
    DeployedPoliciesAndFeesContracts private deployedPoliciesAndFeesContracts;

    function setUp() public {
        WETHToken = vm.envAddress("WETHTOKEN");
        relayHub = vm.envAddress("RELAYHUB");
        forwarder = vm.envAddress("FORWARDER");
        MLNToken = vm.envAddress("MLNTOKEN");
        MLNBurner = vm.envAddress("MLNBURNER");
        depositCoolDown = vm.envUint("DEPOSIT_COOLDOWN"); //60
        depositMaxTotal = vm.envUint("DEPOSIT_MAX_TOTAL"); //1000000000000000000
        relayFeeMaxBase = vm.envUint("RELAY_FEE_MAX_BASE"); //1000000000000000000
        relayFeeMaxPercent = vm.envUint("RELAY_FEE_MAX_PERCENT"); //1
        positionsLimit = vm.envUint("POSITIONS_LIMIT"); //6
        staleRateThreshold = vm.envUint("STALE_RATE_THRESHOLD"); //31536000(1 year)
        bypassableAdaptersListId = vm.envUint("BYPASSABLE_ADAPTERS_LIST_ID"); //10
        tolerancePeriodDuration = vm.envUint("TOLERANCE_PERIOD_DURATION"); //30
        pricelessAssetBypassTimelock = vm.envUint("PRICELESS_ASSET_BYPASS_TIMELOCK"); //1
        pricelessAssetBypassTimeLimit = vm.envUint("PRICELESS_ASSET_BYPASS_TIMELIMIT"); //1
    }

    function run() public {
        vm.startBroadcast();

        _deployCoreContracts();
        _deployExtensionContracts();
        _deployPoliciesAndFees();

        vm.stopBroadcast();
    }

    function _deployCoreContracts() private {
        deployedCoreContracts.dispatcher = address(new Dispatcher());
        console.log("Dispatcher Contract Address: ", deployedCoreContracts.dispatcher);

        deployedCoreContracts.gasRelayPayMasterLib = address(new GasRelayPaymasterLib(WETHToken, relayHub, forwarder, depositCoolDown, depositMaxTotal, relayFeeMaxBase, relayFeeMaxPercent));
        console.log("Gas Relay Pay Master Lib Address: ", deployedCoreContracts.gasRelayPayMasterLib);

        deployedCoreContracts.gasRelayPayMasterFactory = address(new GasRelayPaymasterFactory(deployedCoreContracts.dispatcher, deployedCoreContracts.gasRelayPayMasterLib));
        console.log("Gas Relay Pay Master Factory Address", deployedCoreContracts.gasRelayPayMasterFactory);

        deployedCoreContracts.fundDeployer = address(new FundDeployer(deployedCoreContracts.dispatcher, deployedCoreContracts.gasRelayPayMasterFactory));
        console.log("Fund Deployer Address:", deployedCoreContracts.fundDeployer);

        deployedCoreContracts.policyManager = address(new PolicyManager(deployedCoreContracts.fundDeployer, deployedCoreContracts.gasRelayPayMasterFactory));
        console.log("Policy Manager Address:", deployedCoreContracts.policyManager);
    }

    function _deployExtensionContracts() private {
        deployedExtensionContracts.externalPositionFactory = address(new ExternalPositionFactory(deployedCoreContracts.dispatcher));
        console.log("External Position Factory Address: ", deployedExtensionContracts.externalPositionFactory);

        deployedExtensionContracts.externalPositionManager = address(new ExternalPositionManager(deployedCoreContracts.fundDeployer, deployedExtensionContracts.externalPositionFactory, deployedCoreContracts.policyManager));
        console.log("External Position Manager Address: ", deployedExtensionContracts.externalPositionManager);

        deployedExtensionContracts.protocolFeeReserveLib = address(new ProtocolFeeReserveLib());
        console.log("Protocol Free Reserve Lib. Address: ", deployedExtensionContracts.protocolFeeReserveLib);

        deployedExtensionContracts.protocolFeeTracker = address(new ProtocolFeeTracker(deployedCoreContracts.fundDeployer));
        console.log("Protocol Free Tracker Address: ", deployedExtensionContracts.protocolFeeTracker);

        deployedExtensionContracts.vaultLib = address(new VaultLib(deployedExtensionContracts.externalPositionManager, deployedCoreContracts.gasRelayPayMasterFactory, deployedExtensionContracts.protocolFeeReserveLib, deployedExtensionContracts.protocolFeeTracker, MLNToken, MLNBurner, WETHToken, positionsLimit));
        console.log("Vault Lib. Address: ", deployedExtensionContracts.vaultLib);

        deployedExtensionContracts.valueInterpreter = address(new ValueInterpreter(deployedCoreContracts.fundDeployer, WETHToken, staleRateThreshold));
        console.log("Value Interpreter: ", deployedExtensionContracts.valueInterpreter);

        deployedExtensionContracts.feeManager = address(new FeeManager(deployedCoreContracts.fundDeployer));
        console.log("Fee Manager Address: ", deployedExtensionContracts.feeManager);

        deployedExtensionContracts.integrationManager = address(new IntegrationManager(deployedCoreContracts.fundDeployer, deployedCoreContracts.policyManager, deployedExtensionContracts.valueInterpreter));
        console.log("Integration Manager Address: ", deployedExtensionContracts.integrationManager);

        deployedExtensionContracts.comptrollerLib = address(new ComptrollerLib(deployedCoreContracts.dispatcher, deployedExtensionContracts.protocolFeeReserveLib, deployedCoreContracts.fundDeployer, deployedExtensionContracts.valueInterpreter, deployedExtensionContracts.externalPositionManager, deployedExtensionContracts.feeManager, deployedExtensionContracts.integrationManager, deployedCoreContracts.policyManager, deployedCoreContracts.gasRelayPayMasterFactory, MLNToken, WETHToken));
        console.log("Comptroller Lib. Address: ", deployedExtensionContracts.comptrollerLib);

        deployedExtensionContracts.addressListRegistry = address(new AddressListRegistry(deployedCoreContracts.dispatcher));
        console.log("Address List Registry: ", deployedExtensionContracts.addressListRegistry);
    }

    function _deployPoliciesAndFees() private {
        deployedPoliciesAndFeesContracts.minMaxInvestmentPolicy = address(new MinMaxInvestmentPolicy(deployedCoreContracts.policyManager));
        console.log("Min Max Investment Policy Address: ",  deployedPoliciesAndFeesContracts.minMaxInvestmentPolicy);

        deployedPoliciesAndFeesContracts.cumulativeSlippageTolerancePolicy = address(new CumulativeSlippageTolerancePolicy(deployedCoreContracts.policyManager, deployedExtensionContracts.addressListRegistry, deployedExtensionContracts.valueInterpreter, WETHToken, bypassableAdaptersListId, tolerancePeriodDuration, pricelessAssetBypassTimelock, pricelessAssetBypassTimeLimit));
        console.log("Cumulative Slippage Tolerance Policy Address:", deployedPoliciesAndFeesContracts.cumulativeSlippageTolerancePolicy);

        deployedPoliciesAndFeesContracts.managementFee = address(new ManagementFee(deployedExtensionContracts.feeManager));
        console.log("Management Fee Address: ", deployedPoliciesAndFeesContracts.managementFee);

        deployedPoliciesAndFeesContracts.performanceFee = address(new PerformanceFee(deployedExtensionContracts.feeManager));
        console.log("Performance Fee Address: ", deployedPoliciesAndFeesContracts.performanceFee);
    }
}