// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import "forge-std/Test.sol";
import "../src/BridgeManager.sol";

contract MockHypernova {
    event MockMessagePosted(bytes messageData, uint64 toChainId);

    function postMessage(bytes memory messageData, uint64 toChainId) external {
        emit MockMessagePosted(messageData, toChainId);
    }
}

contract BridgeManagerTest is Test {
    BridgeManager public bridgeManager;
    MockHypernova public mockHypernova;

    uint64 constant TO_CHAIN_ID = 80001;
    address constant COMPTROLLER = address(0x123);
    address constant VAULT = address(0x456);
    address constant ASSET_A = address(0xABC);
    address constant ASSET_B = address(0xDEF);
    address constant CALLER_ADDR = address(0xCAFE);

    event FundCreationNotified(
        address indexed comptrollerProxy,
        address indexed vaultProxy,
        address indexed denominationAsset,
        string fundName,
        string fundSymbol
    );
    event FundStatusChangeNotified(
        address indexed comptrollerProxy, address indexed vaultProxy, uint8 indexed operation
    );
    event AssetHoldingsChangeNotified(
        address indexed comptrollerProxy,
        address vaultProxy,
        address[] incomingAssets,
        uint256[] incomingAssetAmounts,
        address[] spendAssets,
        uint256[] spendAssetAmounts,
        uint64 chainId
    );
    event TrackedAssetChangeNotified(
        address indexed comptrollerProxy,
        address indexed vaultProxy,
        address[] trackedAsset,
        uint8 indexed operation,
        uint64 chainId
    );

    struct SourceFundData {
        uint8 messageType;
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

    function setUp() public {
        mockHypernova = new MockHypernova();
        bridgeManager = new BridgeManager(address(mockHypernova), TO_CHAIN_ID);
    }

    // ========================================================================
    // TEST: notifyFundCreation
    // ========================================================================
    function test_NotifyFundCreation_EncodingAndMessage() public {
        string memory name = "Test";
        string memory symbol = "TST";
        address denominationAsset = address(0x999);

        vm.recordLogs();
        bridgeManager.notifyFundCreation(CALLER_ADDR, COMPTROLLER, VAULT, denominationAsset, name, symbol);

        Vm.Log[] memory entries = vm.getRecordedLogs();
        (bytes memory sentMsgData, uint64 toChainId) = abi.decode(entries[0].data, (bytes, uint64));

        assertEq(toChainId, TO_CHAIN_ID);

        SourceFundData memory expectedHeader = SourceFundData({
            messageType: 1, // Creation
            sourceChainId: uint64(block.chainid),
            senderAddress: bytes32(uint256(uint160(CALLER_ADDR))),
            vault: bytes32(uint256(uint160(VAULT))),
            comptroller: bytes32(uint256(uint160(COMPTROLLER)))
        });

        bytes memory expectedPayload = abi.encode(expectedHeader, denominationAsset);
        assertEq(keccak256(sentMsgData), keccak256(expectedPayload));
    }

    // ========================================================================
    // TEST: notifyFundStatusChanges
    // ========================================================================
    function test_NotifyFundStatusChanges_EncodingAndMessage() public {
        uint8 operation = 1;

        vm.recordLogs();
        bridgeManager.notifyFundStatusChanges(CALLER_ADDR, COMPTROLLER, VAULT, operation);

        Vm.Log[] memory entries = vm.getRecordedLogs();
        (bytes memory sentMsgData, uint64 toChainId) = abi.decode(entries[0].data, (bytes, uint64));

        assertEq(toChainId, TO_CHAIN_ID);

        SourceFundData memory expectedHeader = SourceFundData({
            messageType: 2, // Status
            sourceChainId: uint64(block.chainid),
            senderAddress: bytes32(uint256(uint160(CALLER_ADDR))),
            vault: bytes32(uint256(uint160(VAULT))),
            comptroller: bytes32(uint256(uint160(COMPTROLLER)))
        });

        bytes memory expectedPayload = abi.encode(expectedHeader, operation);
        assertEq(keccak256(sentMsgData), keccak256(expectedPayload));
    }

    // ========================================================================
    // TEST: notifyAssetHoldingsChange
    // ========================================================================

    function test_NotifyAssetHoldingsChange_Success() public {
        address[] memory incAssets = new address[](1);
        incAssets[0] = ASSET_A;
        uint256[] memory incAmts = new uint256[](1);
        incAmts[0] = 100;

        address[] memory spdAssets = new address[](1);
        spdAssets[0] = ASSET_B;
        uint256[] memory spdAmts = new uint256[](1);
        spdAmts[0] = 50;

        vm.recordLogs();
        bridgeManager.notifyAssetHoldingsChange(CALLER_ADDR, COMPTROLLER, VAULT, incAssets, incAmts, spdAssets, spdAmts);

        Vm.Log[] memory entries = vm.getRecordedLogs();
        (bytes memory sentMsgData,) = abi.decode(entries[0].data, (bytes, uint64));

        // Reconstruct expected bytes based on contract loop
        SourceFundData memory expectedStruct = SourceFundData({
            messageType: 3,
            sourceChainId: uint64(block.chainid),
            senderAddress: bytes32(uint256(uint160(CALLER_ADDR))),
            vault: bytes32(uint256(uint160(VAULT))),
            comptroller: bytes32(uint256(uint160(COMPTROLLER)))
        });

        bytes memory expectedBytes = abi.encode(expectedStruct, uint256(2)); // Total assets = 2

        // Incoming
        expectedBytes = bytes.concat(
            expectedBytes, abi.encode(AssetHoldingChange({assetAddress: ASSET_A, assetOperation: 1, assetAmount: 100}))
        );

        // Spending
        expectedBytes = bytes.concat(
            expectedBytes, abi.encode(AssetHoldingChange({assetAddress: ASSET_B, assetOperation: 2, assetAmount: 50}))
        );

        assertEq(keccak256(sentMsgData), keccak256(expectedBytes));
    }

    // ========================================================================
    // TEST: notifyTrackedAssetChange
    // ========================================================================

    function test_NotifyTrackedAssetChange_Success() public {
        uint8 op = 1; // ADD
        address[] memory assets = new address[](2);
        assets[0] = ASSET_A;
        assets[1] = ASSET_B;

        vm.recordLogs();
        bridgeManager.notifyTrackedAssetChange(CALLER_ADDR, COMPTROLLER, VAULT, assets, op);

        Vm.Log[] memory entries = vm.getRecordedLogs();
        (bytes memory sentMsgData,) = abi.decode(entries[0].data, (bytes, uint64));

        // Verify structure
        SourceFundData memory expectedStruct = SourceFundData({
            messageType: 4,
            sourceChainId: uint64(block.chainid),
            senderAddress: bytes32(uint256(uint160(CALLER_ADDR))),
            vault: bytes32(uint256(uint160(VAULT))),
            comptroller: bytes32(uint256(uint160(COMPTROLLER)))
        });

        bytes memory expectedBytes = abi.encode(expectedStruct, uint256(2));
        for (uint256 i = 0; i < assets.length; i++) {
            expectedBytes = bytes.concat(
                expectedBytes, abi.encode(TrackedAssetChange({assetAddress: assets[i], assetOperation: op}))
            );
        }

        assertEq(keccak256(sentMsgData), keccak256(expectedBytes));
    }

    // ========================================================================
    // NEW TESTS: Input Validation
    // ========================================================================

    function test_Revert_InvalidOperationType() public {
        // Operation must be 1 or 2
        vm.expectRevert(BridgeManager.InvalidInput.selector);
        bridgeManager.notifyFundStatusChanges(CALLER_ADDR, COMPTROLLER, VAULT, 0);

        vm.expectRevert(BridgeManager.InvalidInput.selector);
        bridgeManager.notifyFundStatusChanges(CALLER_ADDR, COMPTROLLER, VAULT, 3);

        address[] memory assets = new address[](1);
        assets[0] = ASSET_A;
        vm.expectRevert(BridgeManager.InvalidInput.selector);
        bridgeManager.notifyTrackedAssetChange(CALLER_ADDR, COMPTROLLER, VAULT, assets, 99);
    }

    // ========================================================================
    // TEST: FundCreationNotified
    // ========================================================================
    function test_Event_FundCreation() public {
        string memory name = "Alpha Fund";
        string memory symbol = "ALP";

        vm.expectEmit(true, true, true, true);
        emit FundCreationNotified(COMPTROLLER, VAULT, ASSET_A, name, symbol);

        bridgeManager.notifyFundCreation(CALLER_ADDR, COMPTROLLER, VAULT, ASSET_A, name, symbol);
    }

    // ========================================================================
    // TEST: FundStatusChangeNotified
    // ========================================================================
    function test_Event_FundStatusChange() public {
        uint8 op = 2;

        vm.expectEmit(true, true, true, true);
        emit FundStatusChangeNotified(COMPTROLLER, VAULT, op);

        bridgeManager.notifyFundStatusChanges(CALLER_ADDR, COMPTROLLER, VAULT, op);
    }

    // ========================================================================
    // TEST: AssetHoldingsChangeNotified
    // ========================================================================
    function test_Event_AssetHoldingsChange() public {
        address[] memory incAssets = new address[](1);
        incAssets[0] = ASSET_A;
        uint256[] memory incAmts = new uint256[](1);
        incAmts[0] = 1000;

        address[] memory spdAssets = new address[](0);
        uint256[] memory spdAmts = new uint256[](0);

        vm.expectEmit(true, false, false, true);
        emit AssetHoldingsChangeNotified(COMPTROLLER, VAULT, incAssets, incAmts, spdAssets, spdAmts, TO_CHAIN_ID);

        bridgeManager.notifyAssetHoldingsChange(CALLER_ADDR, COMPTROLLER, VAULT, incAssets, incAmts, spdAssets, spdAmts);
    }

    // ========================================================================
    // TEST: TrackedAssetChangeNotified
    // ========================================================================
    function test_Event_TrackedAssetChange() public {
        address[] memory assets = new address[](1);
        assets[0] = ASSET_B;
        uint8 op = 1;

        vm.expectEmit(true, true, false, true);
        emit TrackedAssetChangeNotified(COMPTROLLER, VAULT, assets, op, TO_CHAIN_ID);

        bridgeManager.notifyTrackedAssetChange(CALLER_ADDR, COMPTROLLER, VAULT, assets, op);
    }

    // ========================================================================
    // REVERT: InvalidAddress Checks
    // ========================================================================

    /// @dev Tests that notifyFundCreation reverts if any core address is zero
    function test_Revert_NotifyFundCreation_ZeroAddresses() public {
        vm.expectRevert(BridgeManager.InvalidAddress.selector);
        bridgeManager.notifyFundCreation(address(0), COMPTROLLER, VAULT, ASSET_A, "Name", "SYM");

        vm.expectRevert(BridgeManager.InvalidAddress.selector);
        bridgeManager.notifyFundCreation(CALLER_ADDR, address(0), VAULT, ASSET_A, "Name", "SYM");

        vm.expectRevert(BridgeManager.InvalidAddress.selector);
        bridgeManager.notifyFundCreation(CALLER_ADDR, COMPTROLLER, address(0), ASSET_A, "Name", "SYM");
    }

    /// @dev Tests that notifyFundStatusChanges reverts if core addresses are zero
    function test_Revert_NotifyFundStatus_ZeroAddresses() public {
        vm.expectRevert(BridgeManager.InvalidAddress.selector);
        bridgeManager.notifyFundStatusChanges(address(0), COMPTROLLER, VAULT, 1);

        vm.expectRevert(BridgeManager.InvalidAddress.selector);
        bridgeManager.notifyFundStatusChanges(CALLER_ADDR, address(0), VAULT, 1);
    }

    /// @dev Tests that notifyAssetHoldingsChange reverts if core addresses are zero
    function test_Revert_NotifyAssetHoldings_ZeroAddresses() public {
        address[] memory emptyArr = new address[](0);
        uint256[] memory emptyUint = new uint256[](0);

        vm.expectRevert(BridgeManager.InvalidAddress.selector);
        bridgeManager.notifyAssetHoldingsChange(
            address(0), COMPTROLLER, VAULT, emptyArr, emptyUint, emptyArr, emptyUint
        );
    }

    /// @dev Tests that notifyTrackedAssetChange reverts if comptroller or vault are zero
    function test_Revert_NotifyTrackedAsset_ZeroAddresses() public {
        address[] memory assets = new address[](1);
        assets[0] = ASSET_A;

        vm.expectRevert(BridgeManager.InvalidAddress.selector);
        bridgeManager.notifyTrackedAssetChange(CALLER_ADDR, address(0), VAULT, assets, 1);

        vm.expectRevert(BridgeManager.InvalidAddress.selector);
        bridgeManager.notifyTrackedAssetChange(CALLER_ADDR, COMPTROLLER, address(0), assets, 1);
    }

    // ========================================================================
    // REVERT: InvalidInput Checks
    // ========================================================================

    /// @dev Tests that operation must be 1 (Active) or 2 (Paused)
    function test_Revert_NotifyFundStatus_InvalidOp() public {
        vm.expectRevert(BridgeManager.InvalidInput.selector);
        bridgeManager.notifyFundStatusChanges(CALLER_ADDR, COMPTROLLER, VAULT, 0);

        vm.expectRevert(BridgeManager.InvalidInput.selector);
        bridgeManager.notifyFundStatusChanges(CALLER_ADDR, COMPTROLLER, VAULT, 3);
    }

    /// @dev Tests that tracked asset operation must be 1 (ADD) or 2 (REMOVE)
    function test_Revert_NotifyTrackedAsset_InvalidOp() public {
        address[] memory assets = new address[](1);
        assets[0] = ASSET_A;

        vm.expectRevert(BridgeManager.InvalidInput.selector);
        bridgeManager.notifyTrackedAssetChange(CALLER_ADDR, COMPTROLLER, VAULT, assets, 0);

        vm.expectRevert(BridgeManager.InvalidInput.selector);
        bridgeManager.notifyTrackedAssetChange(CALLER_ADDR, COMPTROLLER, VAULT, assets, 10);
    }

    // ========================================================================
    // REVERT: Admin Functions
    // ========================================================================

    /// @dev Tests that setting bridge to zero address reverts
    function test_Revert_SetBridge_ZeroAddress() public {
        vm.expectRevert(BridgeManager.InvalidAddress.selector);
        bridgeManager.setHypernovaBridgeAddress(address(0));
    }

    /// @notice Fuzz test to ensure notifyFundStatusChanges ONLY accepts 1 and 2
    /// @param op Random uint8 value generated by the fuzzer
    function testFuzz_Revert_NotifyFundStatus_InvalidOp(uint8 op) public {
        // We assume op is NOT 1 or 2. If the fuzzer picks 1 or 2, it skips this run.
        vm.assume(op == 0 || op > 2);

        vm.expectRevert(BridgeManager.InvalidInput.selector);
        bridgeManager.notifyFundStatusChanges(CALLER_ADDR, COMPTROLLER, VAULT, op);
    }

    /// @notice Fuzz test to ensure notifyTrackedAssetChange ONLY accepts 1 and 2
    /// @param op Random uint8 value generated by the fuzzer
    function testFuzz_Revert_NotifyTrackedAsset_InvalidOp(uint8 op) public {
        vm.assume(op == 0 || op > 2);

        address[] memory assets = new address[](1);
        assets[0] = ASSET_A;

        vm.expectRevert(BridgeManager.InvalidInput.selector);
        bridgeManager.notifyTrackedAssetChange(CALLER_ADDR, COMPTROLLER, VAULT, assets, op);
    }

    /// @notice Fuzz test for successful status changes to ensure both 1 and 2 work
    /// @param op Random uint8 value restricted to 1 or 2
    function testFuzz_NotifyFundStatus_ValidOp(uint8 op) public {
        // Bound the input to only 1 or 2
        op = uint8(bound(op, 1, 2));

        // Expect the event to be emitted correctly for any valid op
        vm.expectEmit(true, true, true, true);
        emit FundStatusChangeNotified(COMPTROLLER, VAULT, op);

        bridgeManager.notifyFundStatusChanges(CALLER_ADDR, COMPTROLLER, VAULT, op);
    }
}
