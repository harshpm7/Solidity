// SPDX-License-Identifier: MIT
pragma solidity >=0.6.0 <0.9.0;

interface IBridgeManager {
    function notifyAssetHoldingsChange(
        address caller,
        address comptrollerProxy,
        address vaultProxy,
        address[] calldata incomingAssets,
        uint256[] calldata incomingAssetAmounts,
        address[] calldata spendAssets,
        uint256[] calldata spendAssetAmounts
    ) external;

    function notifyTrackedAssetChange(
        address comptrollerProxy,
        address vaultProxy,
        address[] memory trackedAssets,
        uint8 operation // 1 = ADD, 2 = REMOVE
    ) external;

    function notifyFundCreation(
        address _caller,
        address _comptrollerProxy,
        address _vaultProxy,
        address _denominationAsset,
        string calldata _fundName,
        string calldata _fundSymbol
    ) external;

    function notifyFundStatusChanges(address _caller, address _comptrollerProxy, address _vaultProxy, uint8 _operation)
        external;
}
