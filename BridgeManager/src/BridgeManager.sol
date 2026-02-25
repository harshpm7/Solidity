// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import "./interfaces/IHypernova.sol";

/// @title BridgeManager
/// @author Senior Smart Contract Engineer
/// @notice Manages cross-chain notifications for fund-related events via the Hypernova bridge.
/// @dev This contract formats local fund state changes into bridge-compatible messages for a destination chain.
contract BridgeManager {
    /// @notice The address of the Hypernova bridge contract.
    address public HYPERNOVA_BRIDGE;

    /// @notice The target chain ID where notifications are sent.
    uint64 public TO_CHAIN_ID;

    /// @notice Emitted when a new fund creation is signaled across the bridge.
    event FundCreationNotified(
        address indexed comptrollerProxy,
        address indexed vaultProxy,
        address indexed denominationAsset,
        string fundName,
        string fundSymbol
    );

    /// @notice Emitted when a fund's status (e.g., active/paused) is changed on the destination chain.
    event FundStatusChangeNotified(
        address indexed comptrollerProxy, address indexed vaultProxy, uint8 indexed operation
    );

    /// @notice Emitted when asset quantities within a fund are updated across the bridge.
    event AssetHoldingsChangeNotified(
        address indexed comptrollerProxy,
        address vaultProxy,
        address[] incomingAssets,
        uint256[] incomingAssetAmounts,
        address[] spendAssets,
        uint256[] spendAssetAmounts,
        uint64 chainId
    );

    /// @notice Emitted when an asset is added or removed from the tracked list of a fund.
    event TrackedAssetChangeNotified(
        address indexed comptrollerProxy,
        address indexed vaultProxy,
        address[] trackedAsset,
        uint8 indexed operation,
        uint64 chainId
    );

    /// @dev Revert when a provided address is the zero address.
    error InvalidAddress();

    /// @dev Revert when an input parameter (like operation type) is out of valid range.
    error InvalidInput();

    struct SourceFundData {
        uint8 messageType; // 1 = notifyFundCreation, 2 = notifyFundStatusChanges, 3 = notifyAssetHoldingsChange, 4 = notifyTrackedAssetChange
        uint64 sourceChainId;
        bytes32 senderAddress;
        bytes32 vault;
        bytes32 comptroller;
    }

    struct AssetHoldingChange {
        address assetAddress;
        uint8 assetOperation;
        uint256 assetAmount;
    }

    struct TrackedAssetChange {
        address assetAddress;
        uint8 assetOperation;
    }

    /// @param _hypernovaBridge The initial Hypernova bridge contract address.
    /// @param _chainId The destination chain ID for all outgoing messages.
    constructor(address _hypernovaBridge, uint64 _chainId) {
        HYPERNOVA_BRIDGE = _hypernovaBridge;
        TO_CHAIN_ID = _chainId;
    }

    /// @notice Notifies the destination chain that a new fund has been created.
    /// @param _caller The address initiating the creation.
    /// @param _comptrollerProxy The fund's comptroller address.
    /// @param _vaultProxy The fund's vault address.
    /// @param _denominationAsset The primary asset address of the fund.
    /// @param _fundName The human-readable name of the fund.
    /// @param _fundSymbol The ticker symbol of the fund.
    function notifyFundCreation(
        address _caller,
        address _comptrollerProxy,
        address _vaultProxy,
        address _denominationAsset,
        string calldata _fundName,
        string calldata _fundSymbol
    ) external {
        if (_caller == address(0) || _comptrollerProxy == address(0) || _vaultProxy == address(0)) {
            revert InvalidAddress();
        }
        SourceFundData memory _messageData = SourceFundData({
            messageType: 1,
            sourceChainId: uint64(block.chainid),
            senderAddress: bytes32(uint256(uint160(_caller))),
            vault: bytes32(uint256(uint160(_vaultProxy))),
            comptroller: bytes32(uint256(uint160(_comptrollerProxy)))
        });

        bytes memory messageData = abi.encode(_messageData, _denominationAsset);

        IHypernova(HYPERNOVA_BRIDGE).postMessage(messageData, TO_CHAIN_ID);

        emit FundCreationNotified(_comptrollerProxy, _vaultProxy, _denominationAsset, _fundName, _fundSymbol);
    }

    /// @notice Notifies the destination chain of a status update for a specific fund.
    /// @param _caller The address initiating the status change.
    /// @param _comptrollerProxy The fund's comptroller address.
    /// @param _vaultProxy The fund's vault address.
    /// @param _operation The type of status change (1 or 2).
    function notifyFundStatusChanges(address _caller, address _comptrollerProxy, address _vaultProxy, uint8 _operation)
        external
    {
        if (_caller == address(0) || _comptrollerProxy == address(0) || _vaultProxy == address(0)) {
            revert InvalidAddress();
        }

        if (_operation == 0 || _operation > 2) {
            revert InvalidInput();
        }

        SourceFundData memory _messageData = SourceFundData({
            messageType: 2,
            sourceChainId: uint64(block.chainid),
            senderAddress: bytes32(uint256(uint160(_caller))),
            vault: bytes32(uint256(uint160(_vaultProxy))),
            comptroller: bytes32(uint256(uint160(_comptrollerProxy)))
        });

        bytes memory messageData = abi.encode(_messageData, _operation);

        IHypernova(HYPERNOVA_BRIDGE).postMessage(messageData, TO_CHAIN_ID);

        emit FundStatusChangeNotified(_comptrollerProxy, _vaultProxy, _operation);
    }

    /// @notice Synchronizes asset holding changes (inflow/outflow) across the bridge.
    /// @dev Iteratively encodes asset arrays into the message payload.
    /// @param _caller The address initiating the asset update.
    /// @param _comptrollerProxy The fund's comptroller address.
    /// @param _vaultProxy The fund's vault address.
    /// @param _incomingAssets Array of asset addresses being added.
    /// @param _incomingAssetAmounts Array of amounts for incoming assets.
    /// @param _spendAssets Array of asset addresses being removed/spent.
    /// @param _spendAssetAmounts Array of amounts for spent assets.
    function notifyAssetHoldingsChange(
        address _caller,
        address _comptrollerProxy,
        address _vaultProxy,
        address[] calldata _incomingAssets,
        uint256[] calldata _incomingAssetAmounts,
        address[] calldata _spendAssets,
        uint256[] calldata _spendAssetAmounts
    ) external {
        if (_caller == address(0) || _comptrollerProxy == address(0) || _vaultProxy == address(0)) {
            revert InvalidAddress();
        }

        uint256 _totalAssets = _incomingAssets.length + _spendAssets.length;

        SourceFundData memory _messageData = SourceFundData({
            messageType: 3,
            sourceChainId: uint64(block.chainid),
            senderAddress: bytes32(uint256(uint160(_caller))),
            vault: bytes32(uint256(uint160(_vaultProxy))),
            comptroller: bytes32(uint256(uint160(_comptrollerProxy)))
        });

        bytes memory messageData = abi.encode(_messageData, _totalAssets);

        for (uint256 i = 0; i < _incomingAssets.length; i++) {
            AssetHoldingChange memory _assetDetails = AssetHoldingChange({
                assetAddress: _incomingAssets[i], assetOperation: 1, assetAmount: _incomingAssetAmounts[i]
            });
            messageData = bytes.concat(messageData, abi.encode(_assetDetails));
        }

        for (uint256 i = 0; i < _spendAssets.length; i++) {
            AssetHoldingChange memory _assetDetails = AssetHoldingChange({
                assetAddress: _spendAssets[i], assetOperation: 2, assetAmount: _spendAssetAmounts[i]
            });
            messageData = bytes.concat(messageData, abi.encode(_assetDetails));
        }

        IHypernova(HYPERNOVA_BRIDGE).postMessage(messageData, TO_CHAIN_ID);

        emit AssetHoldingsChangeNotified(
            _comptrollerProxy,
            _vaultProxy,
            _incomingAssets,
            _incomingAssetAmounts,
            _spendAssets,
            _spendAssetAmounts,
            TO_CHAIN_ID
        );
    }

    /// @notice Notifies the destination chain of changes to the fund's tracked asset list.
    /// @param _caller The address initiating the tracking change.
    /// @param _comptrollerProxy The fund's comptroller address.
    /// @param _vaultProxy The fund's vault address.
    /// @param _trackedAssets The addresses of the asset being updated.
    /// @param _operation 1 for ADD, 2 for REMOVE.
    function notifyTrackedAssetChange(
        address _caller,
        address _comptrollerProxy,
        address _vaultProxy,
        address[] memory _trackedAssets,
        uint8 _operation
    ) external {
        if (_comptrollerProxy == address(0) || _vaultProxy == address(0)) {
            revert InvalidAddress();
        }

        if (_operation == 0 || _operation > 2) {
            revert InvalidInput();
        }

        SourceFundData memory _messageData = SourceFundData({
            messageType: 4,
            sourceChainId: uint64(block.chainid),
            senderAddress: bytes32(uint256(uint160(_caller))),
            vault: bytes32(uint256(uint160(_vaultProxy))),
            comptroller: bytes32(uint256(uint160(_comptrollerProxy)))
        });

        uint256 _totalAssets = _trackedAssets.length;

        bytes memory messageData = abi.encode(_messageData, _totalAssets);

        for (uint256 i = 0; i < _totalAssets; i++) {
            TrackedAssetChange memory _trackedAssetDetails =
                TrackedAssetChange({assetAddress: _trackedAssets[i], assetOperation: _operation});

            messageData = bytes.concat(messageData, abi.encode(_trackedAssetDetails));
        }

        IHypernova(HYPERNOVA_BRIDGE).postMessage(messageData, TO_CHAIN_ID);

        emit TrackedAssetChangeNotified(_comptrollerProxy, _vaultProxy, _trackedAssets, _operation, TO_CHAIN_ID);
    }

    /// @notice Updates the Hypernova bridge contract address.
    /// @param _hypernovaBridge The new bridge address.
    /// @return The newly set bridge address.
    function setHypernovaBridgeAddress(address _hypernovaBridge) external returns (address) {
        if (_hypernovaBridge == address(0)) revert InvalidAddress();

        HYPERNOVA_BRIDGE = _hypernovaBridge;
        return HYPERNOVA_BRIDGE;
    }
}
