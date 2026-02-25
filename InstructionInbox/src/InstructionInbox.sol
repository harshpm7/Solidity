// SPDX-License-Identifier: MIT
pragma solidity ^0.8.22;

import {Initializable} from "../lib/openzeppelin-contracts-upgradeable/contracts/proxy/utils/Initializable.sol";
import {UUPSUpgradeable} from "../lib/openzeppelin-contracts-upgradeable/contracts/proxy/utils/UUPSUpgradeable.sol";
import {OwnableUpgradeable} from "../lib/openzeppelin-contracts-upgradeable/contracts/access/OwnableUpgradeable.sol";
import {
    ReentrancyGuardUpgradeable
} from "../lib/openzeppelin-contracts-upgradeable/contracts/utils/ReentrancyGuardUpgradeable.sol";
import {PausableUpgradeable} from "../lib/openzeppelin-contracts-upgradeable/contracts/utils/PausableUpgradeable.sol";

import {IVault} from "AssetManager/contracts/release/core/fund/vault/IVault.sol";
import {IComptroller} from "AssetManager/contracts/release/core/fund/comptroller/IComptroller.sol";
import {IFundDeployer} from "AssetManager/contracts/release/core/fund-deployer/IFundDeployer.sol";

/**
 * @title InstructionInbox
 * @author Supra
 * @notice Executes cross-chain trading orders through a trusted bridge/router
 * @dev Validates messages and executes trades via Comptroller integration
 */
contract InstructionInbox is
    Initializable,
    UUPSUpgradeable,
    OwnableUpgradeable,
    ReentrancyGuardUpgradeable,
    PausableUpgradeable
{
    // State variables
    address public trustedBridge;
    address public integrationManager;
    address public fundDeployerContract;

    uint8 public MSG_ASSET_MANAGEMENT;
    uint256 public actionId; //In future we can create a mapping against message type

    // Mapping of allowed source chains
    mapping(uint256 => bool) public allowedSourceChains;

    // Mapping of allowed comptrollers
    mapping(address => bool) public allowedComptrollers;

    event TrustedBridgeUpdated(address indexed oldBridge, address indexed newBridge);
    event IntegrationManagerUpdated(address indexed oldManager, address indexed newManager);
    event ComptrollerStatusUpdated(address indexed comptroller, bool allowed);
    event SourceChainStatusUpdated(uint256 indexed chainId, bool allowed);
    event FunctionCallInitiated(address sender, uint64 messageType, uint256 actionId);
    event FundCreationInitiated(address indexed vaultAddress, string fundName, string fundSymbol);

    // Custom errors
    error UnauthorizedBridge();
    error UnauthorizedSourceChain();
    error ZeroAddress();
    error UnauthorizedComptroller(address);
    error InvalidInput();
    error NotNominatedOwner();

    /**
     * @notice Constructor
     */
    constructor() {
        _disableInitializers();
    }

    function initialize(address _trustedBridge, address _integrationManager, address _fundDeployer) public initializer {
        __Ownable_init(msg.sender);
        __ReentrancyGuard_init();
        __Pausable_init();

        if (_trustedBridge == address(0) || _integrationManager == address(0) || _fundDeployer == address(0)) {
            revert ZeroAddress();
        }

        trustedBridge = _trustedBridge;
        integrationManager = _integrationManager;
        fundDeployerContract = _fundDeployer;
        MSG_ASSET_MANAGEMENT = 1;
        actionId = 0;
    }

    function _authorizeUpgrade(address newImplementation) internal override onlyOwner {}

    /**
     * @notice Deploys a new vault and assigns control to the InstructionInbox
     * @param _fundName Name of the fund
     * @param _fundSymbol Symbol of the fund
     * @param _denominationAsset Asset used for share accounting
     * @param _shareActionTimeLock Time-lock applied to share actions
     * @param _feeManagerConfigData Encoded fee configuration for the vault
     * @param _policyManagerConfigData Encoded policy configuration for the vault
     */
    function createFund(
        string memory _fundName,
        string memory _fundSymbol,
        address _denominationAsset,
        uint256 _shareActionTimeLock,
        bytes memory _feeManagerConfigData,
        bytes memory _policyManagerConfigData
    ) external nonReentrant {
        (address comptrollerAddress, address vaultAddress) = IFundDeployer(fundDeployerContract)
            .createNewFund(
                address(this),
                _fundName,
                _fundSymbol,
                _denominationAsset,
                _shareActionTimeLock,
                _feeManagerConfigData,
                _policyManagerConfigData
            );

        address[] memory managers = new address[](1);
        managers[0] = address(this);

        IVault(vaultAddress).addAssetManagers(managers);

        emit FundCreationInitiated(vaultAddress, _fundName, _fundSymbol);
    }

    /**
     * @notice Handles incoming cross-chain messages
     * @param srcChainId Source chain ID
     * @param srcSender Source sender address
     * @param payload Encoded OrderBatch data
     */
    function handleMessage(uint256 srcChainId, address srcSender, bytes calldata payload)
        external
        nonReentrant
        whenNotPaused
    {
        // Only Trusted bridge/router can call the function
        if (msg.sender != trustedBridge) revert UnauthorizedBridge();

        // Validate source chain
        if (!allowedSourceChains[srcChainId]) revert UnauthorizedSourceChain();

        (uint8 messageType, uint64 chainId, address destinationAddress, bytes4 messageSubType, bytes memory data) =
            abi.decode(payload, (uint8, uint64, address, bytes4, bytes));

        if (messageType != MSG_ASSET_MANAGEMENT || chainId != block.chainid) {
            revert InvalidInput();
        }

        address comptrollerProxy = IVault(destinationAddress).getAccessor();

        // Validate comptroller
        if (!allowedComptrollers[comptrollerProxy]) {
            revert UnauthorizedComptroller(comptrollerProxy);
        }

        IComptroller(comptrollerProxy).callOnExtension(integrationManager, actionId, data);

        emit FunctionCallInitiated(srcSender, messageType, actionId);
    }

    /**
     * @notice Updates the trusted bridge address
     * @param _newBridge New bridge address
     */
    function setTrustedBridge(address _newBridge) external onlyOwner {
        if (_newBridge == address(0)) revert ZeroAddress();
        address oldBridge = trustedBridge;
        trustedBridge = _newBridge;
        emit TrustedBridgeUpdated(oldBridge, _newBridge);
    }

    /**
     * @notice Updates the integration manager address
     * @param _newManager New integration manager address
     */
    function setIntegrationManager(address _newManager) external onlyOwner {
        if (_newManager == address(0)) revert ZeroAddress();
        address oldManager = integrationManager;
        integrationManager = _newManager;
        emit IntegrationManagerUpdated(oldManager, _newManager);
    }

    /**
     * @notice Updates the FundDeployer contract address
     * @param _fundDeployer New FundDeployer address
     * @dev This allows upgrading releases
     */
    function setFundDeployer(address _fundDeployer) external onlyOwner {
        if (_fundDeployer == address(0)) {
            revert ZeroAddress();
        }
        fundDeployerContract = _fundDeployer;
    }

    /**
     * @notice Sets comptroller authorization status
     * @param _comptroller Comptroller address
     * @param _allowed Authorization status
     */
    function setComptrollerStatus(address _comptroller, bool _allowed) external onlyOwner {
        if (_comptroller == address(0)) revert ZeroAddress();
        allowedComptrollers[_comptroller] = _allowed;
        emit ComptrollerStatusUpdated(_comptroller, _allowed);
    }

    /**
     * @notice Sets source chain authorization status
     * @param _chainId Chain ID
     * @param _allowed Authorization status
     */
    function setSourceChainStatus(uint256 _chainId, bool _allowed) external onlyOwner {
        if (_chainId == 0) revert InvalidInput();
        allowedSourceChains[_chainId] = _allowed;
        emit SourceChainStatusUpdated(_chainId, _allowed);
    }

    /**
     * @notice Batch set multiple comptroller statuses
     * @param _comptrollers Array of comptroller addresses
     * @param _allowed Authorization status for all
     */
    function batchSetComptrollerStatus(address[] calldata _comptrollers, bool _allowed) external onlyOwner {
        for (uint256 i = 0; i < _comptrollers.length; i++) {
            if (_comptrollers[i] == address(0)) revert ZeroAddress();
            allowedComptrollers[_comptrollers[i]] = _allowed;
            emit ComptrollerStatusUpdated(_comptrollers[i], _allowed);
        }
    }

    /**
     * @notice Emergency pause function
     */
    function pause() external onlyOwner {
        _pause();
    }

    /**
     * @notice Unpause function
     */
    function unpause() external onlyOwner {
        _unpause();
    }
}
