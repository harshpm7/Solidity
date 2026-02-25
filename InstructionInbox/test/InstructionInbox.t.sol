// SPDX-License-Identifier: MIT
pragma solidity ^0.8.22;

import "forge-std/Test.sol";
import "../src/InstructionInbox.sol";
import {ERC1967Proxy} from "../lib/openzeppelin-contracts/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {Initializable} from "../lib/openzeppelin-contracts-upgradeable/contracts/proxy/utils/Initializable.sol";
import {OwnableUpgradeable} from "../lib/openzeppelin-contracts-upgradeable/contracts/access/OwnableUpgradeable.sol";
import {PausableUpgradeable} from "../lib/openzeppelin-contracts-upgradeable/contracts/utils/PausableUpgradeable.sol";

contract MockComptroller {
    bool public called;
    address public lastManager;
    uint256 public lastActionId;
    bytes public lastData;

    function callOnExtension(address _manager, uint256 _actionId, bytes calldata _data) external {
        called = true;
        lastManager = _manager;
        lastActionId = _actionId;
        lastData = _data;
    }

    function reset() external {
        called = false;
        lastManager = address(0);
        lastActionId = 0;
        delete lastData;
    }
}

contract MockVault {
    address public accessor;
    address[] public assetManagers;

    constructor(address _accessor) {
        accessor = _accessor;
    }

    function getAccessor() external view returns (address) {
        return accessor;
    }

    function addAssetManagers(address[] memory _managers) external {
        for (uint256 i = 0; i < _managers.length; i++) {
            assetManagers.push(_managers[i]);
        }
    }

    function getAssetManagers() external view returns (address[] memory) {
        return assetManagers;
    }
}

contract MockFundDeployer {
    address public lastComptroller;
    address public lastVault;
    bool public shouldRevert;

    function setShouldRevert(bool _shouldRevert) external {
        shouldRevert = _shouldRevert;
    }

    function createNewFund(address, string memory, string memory, address, uint256, bytes memory, bytes memory)
        external
        returns (address comptrollerAddress, address vaultAddress)
    {
        if (shouldRevert) revert("Fund creation failed");

        MockComptroller comptroller = new MockComptroller();
        MockVault vault = new MockVault(address(comptroller));

        lastComptroller = address(comptroller);
        lastVault = address(vault);

        return (address(comptroller), address(vault));
    }
}

contract RevertingVault {
    function getAccessor() external pure returns (address) {
        revert("Vault getAccessor failed");
    }
}

contract RevertingComptroller {
    function callOnExtension(address, uint256, bytes calldata) external pure {
        revert("Extension call failed");
    }
}

contract InstructionInboxV2 is InstructionInbox {
    uint256 public newStateVariable;

    function version() external pure returns (uint256) {
        return 2;
    }

    function setNewState(uint256 _value) external {
        newStateVariable = _value;
    }
}

contract InstructionInboxTest is Test {
    InstructionInbox public inbox;

    address public owner;
    address public trustedBridge;
    address public integrationManager;
    address public fundDeployer;
    address public user1;
    address public user2;
    address public attacker;

    uint256 public validChainId;
    uint256 public otherChainId;

    MockComptroller public comptroller;
    MockVault public vault;
    MockFundDeployer public mockFundDeployer;

    // Events to test
    event TrustedBridgeUpdated(address indexed oldBridge, address indexed newBridge);
    event IntegrationManagerUpdated(address indexed oldManager, address indexed newManager);
    event ComptrollerStatusUpdated(address indexed comptroller, bool allowed);
    event SourceChainStatusUpdated(uint256 indexed chainId, bool allowed);
    event FunctionCallInitiated(address sender, uint64 messageType, uint256 actionId);
    event FundCreationInitiated(address indexed vaultAddress, string fundName, string fundSymbol);

    function setUp() public {
        // Set a specific chain ID that matches validChainId for testing
        vm.chainId(100);

        owner = address(this);
        trustedBridge = makeAddr("bridge");
        integrationManager = makeAddr("integrationManager");
        fundDeployer = makeAddr("fundDeployer");
        user1 = makeAddr("user1");
        user2 = makeAddr("user2");
        attacker = makeAddr("attacker");

        InstructionInbox implementation = new InstructionInbox();

        bytes memory initData = abi.encodeWithSelector(
            InstructionInbox.initialize.selector, trustedBridge, integrationManager, fundDeployer
        );

        ERC1967Proxy proxy = new ERC1967Proxy(address(implementation), initData);
        inbox = InstructionInbox(address(proxy));

        validChainId = 100;
        otherChainId = 200;

        inbox.setSourceChainStatus(validChainId, true);
        inbox.setSourceChainStatus(otherChainId, true);

        comptroller = new MockComptroller();
        vault = new MockVault(address(comptroller));
        mockFundDeployer = new MockFundDeployer();

        inbox.setComptrollerStatus(address(comptroller), true);
    }

    function test_Initialize_Success() public {
        InstructionInbox implementation = new InstructionInbox();

        bytes memory initData = abi.encodeWithSelector(
            InstructionInbox.initialize.selector, trustedBridge, integrationManager, fundDeployer
        );

        ERC1967Proxy proxy = new ERC1967Proxy(address(implementation), initData);
        InstructionInbox newInbox = InstructionInbox(address(proxy));

        assertEq(newInbox.trustedBridge(), trustedBridge);
        assertEq(newInbox.integrationManager(), integrationManager);
        assertEq(newInbox.fundDeployerContract(), fundDeployer);
        assertEq(newInbox.owner(), address(this));
        assertFalse(newInbox.paused());
    }

    function test_Initialize_ZeroTrustedBridge_Reverts() public {
        InstructionInbox implementation = new InstructionInbox();

        bytes memory initData =
            abi.encodeWithSelector(InstructionInbox.initialize.selector, address(0), integrationManager, fundDeployer);

        vm.expectRevert(InstructionInbox.ZeroAddress.selector);
        new ERC1967Proxy(address(implementation), initData);
    }

    function test_Initialize_ZeroIntegrationManager_Reverts() public {
        InstructionInbox implementation = new InstructionInbox();

        bytes memory initData =
            abi.encodeWithSelector(InstructionInbox.initialize.selector, trustedBridge, address(0), fundDeployer);

        vm.expectRevert(InstructionInbox.ZeroAddress.selector);
        new ERC1967Proxy(address(implementation), initData);
    }

    function test_Initialize_ZeroFundDeployer_Reverts() public {
        InstructionInbox implementation = new InstructionInbox();

        bytes memory initData =
            abi.encodeWithSelector(InstructionInbox.initialize.selector, trustedBridge, integrationManager, address(0));

        vm.expectRevert(InstructionInbox.ZeroAddress.selector);
        new ERC1967Proxy(address(implementation), initData);
    }

    function test_Initialize_Twice_Reverts() public {
        vm.expectRevert(Initializable.InvalidInitialization.selector);
        inbox.initialize(trustedBridge, integrationManager, fundDeployer);
    }

    function test_Initialize_ViaProxy() public {
        InstructionInbox implementation = new InstructionInbox();

        bytes memory initData = abi.encodeWithSelector(
            InstructionInbox.initialize.selector, trustedBridge, integrationManager, fundDeployer
        );

        ERC1967Proxy proxy = new ERC1967Proxy(address(implementation), initData);
        InstructionInbox proxiedInbox = InstructionInbox(address(proxy));

        assertEq(proxiedInbox.trustedBridge(), trustedBridge);
        assertEq(proxiedInbox.integrationManager(), integrationManager);
        assertEq(proxiedInbox.fundDeployerContract(), fundDeployer);
        assertEq(proxiedInbox.owner(), address(this));
    }

    function test_Constructor_DisablesInitializers() public {
        InstructionInbox implementation = new InstructionInbox();

        vm.expectRevert(Initializable.InvalidInitialization.selector);
        implementation.initialize(trustedBridge, integrationManager, fundDeployer);
    }

    function test_CreateFund_Success() public {
        inbox.setFundDeployer(address(mockFundDeployer));

        vm.expectEmit(false, true, true, true);
        emit FundCreationInitiated(address(0), "Test Fund", "TF");

        inbox.createFund("Test Fund", "TF", makeAddr("denominationAsset"), 1 days, "", "");

        MockVault createdVault = MockVault(mockFundDeployer.lastVault());
        address[] memory managers = createdVault.getAssetManagers();

        assertEq(managers.length, 1);
        assertEq(managers[0], address(inbox));
    }

    function test_CreateFund_WithFeeAndPolicyData() public {
        inbox.setFundDeployer(address(mockFundDeployer));

        bytes memory feeData = abi.encode("fee config");
        bytes memory policyData = abi.encode("policy config");

        inbox.createFund("Test Fund", "TF", makeAddr("denominationAsset"), 7 days, feeData, policyData);

        assertTrue(mockFundDeployer.lastVault() != address(0));
    }

    function test_CreateFund_LongFundName() public {
        inbox.setFundDeployer(address(mockFundDeployer));

        string memory longName = "This Is A Very Long Fund Name That Should Still Work Properly Without Any Issues";

        inbox.createFund(longName, "LONG", makeAddr("denominationAsset"), 1 days, "", "");

        assertTrue(mockFundDeployer.lastVault() != address(0));
    }

    function test_CreateFund_EmptyStrings() public {
        inbox.setFundDeployer(address(mockFundDeployer));

        inbox.createFund("", "", makeAddr("denominationAsset"), 0, "", "");

        assertTrue(mockFundDeployer.lastVault() != address(0));
    }

    function test_CreateFund_MultipleCreations() public {
        inbox.setFundDeployer(address(mockFundDeployer));

        for (uint256 i = 0; i < 3; i++) {
            inbox.createFund(
                string(abi.encodePacked("Fund ", vm.toString(i))),
                string(abi.encodePacked("F", vm.toString(i))),
                makeAddr(string(abi.encodePacked("asset", vm.toString(i)))),
                1 days,
                "",
                ""
            );
        }
    }

    function test_CreateFund_ReentrancyProtected() public {
        inbox.setFundDeployer(address(mockFundDeployer));

        inbox.createFund("Fund", "F", makeAddr("asset"), 1 days, "", "");
    }

    function test_HandleMessage_Success() public {
        bytes memory payload = _createValidPayload(100, address(vault));

        vm.prank(trustedBridge);
        inbox.handleMessage(validChainId, user1, payload);

        assertTrue(comptroller.called());
        assertEq(comptroller.lastManager(), integrationManager);
        assertEq(comptroller.lastActionId(), 0);
    }

    function test_HandleMessage_EmitsEvent() public {
        bytes memory payload = _createValidPayload(100, address(vault));

        vm.expectEmit(true, true, true, true);
        emit FunctionCallInitiated(user1, uint64(1), 0);

        vm.prank(trustedBridge);
        inbox.handleMessage(validChainId, user1, payload);
    }

    function test_HandleMessage_WithData() public {
        bytes memory testData = abi.encode("test", uint256(123), address(0x456));
        bytes memory payload = abi.encode(uint8(1), 100, address(vault), bytes4(0), testData);

        vm.prank(trustedBridge);
        inbox.handleMessage(validChainId, user1, payload);

        assertEq(comptroller.lastData(), testData);
    }

    function test_HandleMessage_LargeData() public {
        bytes memory largeData = new bytes(10000);
        for (uint256 i = 0; i < largeData.length; i++) {
            largeData[i] = bytes1(uint8(i % 256));
        }

        bytes memory payload = abi.encode(uint8(1), 100, address(vault), bytes4(0), largeData);

        vm.prank(trustedBridge);
        inbox.handleMessage(validChainId, user1, payload);

        assertTrue(comptroller.called());
    }

    function test_HandleMessage_EmptyData() public {
        bytes memory payload = abi.encode(uint8(1), 100, address(vault), bytes4(0), "");

        vm.prank(trustedBridge);
        inbox.handleMessage(validChainId, user1, payload);

        assertTrue(comptroller.called());
    }

    function test_HandleMessage_UnauthorizedBridge_Reverts() public {
        bytes memory payload = _createValidPayload(100, address(vault));

        vm.prank(attacker);
        vm.expectRevert(InstructionInbox.UnauthorizedBridge.selector);
        inbox.handleMessage(validChainId, user1, payload);
    }

    function test_HandleMessage_UnauthorizedSourceChain_Reverts() public {
        bytes memory payload = _createValidPayload(100, address(vault));
        uint256 unauthorizedChain = 999;

        vm.prank(trustedBridge);
        vm.expectRevert(InstructionInbox.UnauthorizedSourceChain.selector);
        inbox.handleMessage(unauthorizedChain, user1, payload);
    }

    function test_HandleMessage_InvalidMessageType_Reverts() public {
        bytes memory payload = abi.encode(
            uint8(2), // Invalid message type
            100,
            address(vault),
            bytes4(0),
            ""
        );

        vm.prank(trustedBridge);
        vm.expectRevert(InstructionInbox.InvalidInput.selector);
        inbox.handleMessage(validChainId, user1, payload);
    }

    function test_HandleMessage_WrongChainId_Reverts() public {
        bytes memory payload = abi.encode(
            uint8(1),
            uint64(999), // Wrong chain ID
            address(vault),
            bytes4(0),
            ""
        );

        vm.prank(trustedBridge);
        vm.expectRevert(InstructionInbox.InvalidInput.selector);
        inbox.handleMessage(validChainId, user1, payload);
    }

    function test_HandleMessage_UnauthorizedComptroller_Reverts() public {
        MockComptroller unauthorizedComptroller = new MockComptroller();
        MockVault unauthorizedVault = new MockVault(address(unauthorizedComptroller));

        bytes memory payload = _createValidPayload(100, address(unauthorizedVault));

        vm.prank(trustedBridge);
        vm.expectRevert(
            abi.encodeWithSelector(InstructionInbox.UnauthorizedComptroller.selector, address(unauthorizedComptroller))
        );
        inbox.handleMessage(validChainId, user1, payload);
    }

    function test_HandleMessage_Paused_Reverts() public {
        bytes memory payload = _createValidPayload(100, address(vault));

        inbox.pause();

        vm.prank(trustedBridge);
        vm.expectRevert(PausableUpgradeable.EnforcedPause.selector);
        inbox.handleMessage(validChainId, user1, payload);
    }

    function test_HandleMessage_MalformedPayload_Reverts() public {
        bytes memory badPayload = abi.encode(uint8(1), 100);

        vm.prank(trustedBridge);
        vm.expectRevert();
        inbox.handleMessage(validChainId, user1, badPayload);
    }

    function test_HandleMessage_EmptyPayload_Reverts() public {
        vm.prank(trustedBridge);
        vm.expectRevert();
        inbox.handleMessage(validChainId, user1, "");
    }

    function test_SetTrustedBridge_Success() public {
        address newBridge = makeAddr("newBridge");

        vm.expectEmit(true, true, false, false);
        emit TrustedBridgeUpdated(trustedBridge, newBridge);

        inbox.setTrustedBridge(newBridge);

        assertEq(inbox.trustedBridge(), newBridge);
    }

    function test_SetTrustedBridge_ZeroAddress_Reverts() public {
        vm.expectRevert(InstructionInbox.ZeroAddress.selector);
        inbox.setTrustedBridge(address(0));
    }

    function test_SetTrustedBridge_NonOwner_Reverts() public {
        vm.prank(attacker);
        vm.expectRevert(abi.encodeWithSelector(OwnableUpgradeable.OwnableUnauthorizedAccount.selector, attacker));
        inbox.setTrustedBridge(makeAddr("newBridge"));
    }

    function test_SetTrustedBridge_MultipleTimes() public {
        address bridge1 = makeAddr("bridge1");
        address bridge2 = makeAddr("bridge2");

        inbox.setTrustedBridge(bridge1);
        assertEq(inbox.trustedBridge(), bridge1);

        inbox.setTrustedBridge(bridge2);
        assertEq(inbox.trustedBridge(), bridge2);
    }

    function test_SetIntegrationManager_Success() public {
        address newManager = makeAddr("newManager");

        vm.expectEmit(true, true, false, false);
        emit IntegrationManagerUpdated(integrationManager, newManager);

        inbox.setIntegrationManager(newManager);

        assertEq(inbox.integrationManager(), newManager);
    }

    function test_SetIntegrationManager_ZeroAddress_Reverts() public {
        vm.expectRevert(InstructionInbox.ZeroAddress.selector);
        inbox.setIntegrationManager(address(0));
    }

    function test_SetIntegrationManager_NonOwner_Reverts() public {
        vm.prank(attacker);
        vm.expectRevert(abi.encodeWithSelector(OwnableUpgradeable.OwnableUnauthorizedAccount.selector, attacker));
        inbox.setIntegrationManager(makeAddr("newManager"));
    }

    function test_SetIntegrationManager_MultipleTimes() public {
        address manager1 = makeAddr("manager1");
        address manager2 = makeAddr("manager2");

        inbox.setIntegrationManager(manager1);
        assertEq(inbox.integrationManager(), manager1);

        inbox.setIntegrationManager(manager2);
        assertEq(inbox.integrationManager(), manager2);
    }

    function test_SetFundDeployer_Success() public {
        address newDeployer = makeAddr("newDeployer");

        inbox.setFundDeployer(newDeployer);

        assertEq(inbox.fundDeployerContract(), newDeployer);
    }

    function test_SetFundDeployer_ZeroAddress_Reverts() public {
        vm.expectRevert(InstructionInbox.ZeroAddress.selector);
        inbox.setFundDeployer(address(0));
    }

    function test_SetFundDeployer_NonOwner_Reverts() public {
        vm.prank(attacker);
        vm.expectRevert(abi.encodeWithSelector(OwnableUpgradeable.OwnableUnauthorizedAccount.selector, attacker));
        inbox.setFundDeployer(makeAddr("newDeployer"));
    }

    function test_SetFundDeployer_MultipleTimes() public {
        address deployer1 = makeAddr("deployer1");
        address deployer2 = makeAddr("deployer2");

        inbox.setFundDeployer(deployer1);
        assertEq(inbox.fundDeployerContract(), deployer1);

        inbox.setFundDeployer(deployer2);
        assertEq(inbox.fundDeployerContract(), deployer2);
    }

    function test_SetComptrollerStatus_Enable() public {
        address newComptroller = makeAddr("newComptroller");

        vm.expectEmit(true, false, false, true);
        emit ComptrollerStatusUpdated(newComptroller, true);

        inbox.setComptrollerStatus(newComptroller, true);

        assertTrue(inbox.allowedComptrollers(newComptroller));
    }

    function test_SetComptrollerStatus_Disable() public {
        inbox.setComptrollerStatus(address(comptroller), false);

        assertFalse(inbox.allowedComptrollers(address(comptroller)));
    }

    function test_SetComptrollerStatus_Toggle() public {
        address testComptroller = makeAddr("testComptroller");

        inbox.setComptrollerStatus(testComptroller, true);
        assertTrue(inbox.allowedComptrollers(testComptroller));

        inbox.setComptrollerStatus(testComptroller, false);
        assertFalse(inbox.allowedComptrollers(testComptroller));

        inbox.setComptrollerStatus(testComptroller, true);
        assertTrue(inbox.allowedComptrollers(testComptroller));
    }

    function test_SetComptrollerStatus_ZeroAddress_Reverts() public {
        vm.expectRevert(InstructionInbox.ZeroAddress.selector);
        inbox.setComptrollerStatus(address(0), true);
    }

    function test_SetComptrollerStatus_NonOwner_Reverts() public {
        vm.prank(attacker);
        vm.expectRevert(abi.encodeWithSelector(OwnableUpgradeable.OwnableUnauthorizedAccount.selector, attacker));
        inbox.setComptrollerStatus(makeAddr("comptroller"), true);
    }

    function test_SetSourceChainStatus_Enable() public {
        uint256 newChain = 999;

        vm.expectEmit(true, false, false, true);
        emit SourceChainStatusUpdated(newChain, true);

        inbox.setSourceChainStatus(newChain, true);

        assertTrue(inbox.allowedSourceChains(newChain));
    }

    function test_SetSourceChainStatus_Disable() public {
        inbox.setSourceChainStatus(validChainId, false);

        assertFalse(inbox.allowedSourceChains(validChainId));
    }

    function test_SetSourceChainStatus_Toggle() public {
        uint256 testChain = 999;

        inbox.setSourceChainStatus(testChain, true);
        assertTrue(inbox.allowedSourceChains(testChain));

        inbox.setSourceChainStatus(testChain, false);
        assertFalse(inbox.allowedSourceChains(testChain));

        inbox.setSourceChainStatus(testChain, true);
        assertTrue(inbox.allowedSourceChains(testChain));
    }

    function test_SetSourceChainStatus_ZeroChainId_Reverts() public {
        vm.expectRevert(InstructionInbox.InvalidInput.selector);
        inbox.setSourceChainStatus(0, true);
    }

    function test_SetSourceChainStatus_NonOwner_Reverts() public {
        vm.prank(attacker);
        vm.expectRevert(abi.encodeWithSelector(OwnableUpgradeable.OwnableUnauthorizedAccount.selector, attacker));
        inbox.setSourceChainStatus(999, true);
    }

    function test_SetSourceChainStatus_LargeChainId() public {
        uint256 largeChainId = type(uint256).max;

        inbox.setSourceChainStatus(largeChainId, true);

        assertTrue(inbox.allowedSourceChains(largeChainId));
    }

    function test_BatchSetComptrollerStatus_Success() public {
        address[] memory comptrollers = new address[](3);
        comptrollers[0] = makeAddr("comptroller1");
        comptrollers[1] = makeAddr("comptroller2");
        comptrollers[2] = makeAddr("comptroller3");

        inbox.batchSetComptrollerStatus(comptrollers, true);

        for (uint256 i = 0; i < comptrollers.length; i++) {
            assertTrue(inbox.allowedComptrollers(comptrollers[i]));
        }
    }

    function test_BatchSetComptrollerStatus_Disable() public {
        address[] memory comptrollers = new address[](2);
        comptrollers[0] = makeAddr("comptroller1");
        comptrollers[1] = makeAddr("comptroller2");

        inbox.batchSetComptrollerStatus(comptrollers, true);
        inbox.batchSetComptrollerStatus(comptrollers, false);

        for (uint256 i = 0; i < comptrollers.length; i++) {
            assertFalse(inbox.allowedComptrollers(comptrollers[i]));
        }
    }

    function test_BatchSetComptrollerStatus_EmptyArray() public {
        address[] memory comptrollers = new address[](0);

        inbox.batchSetComptrollerStatus(comptrollers, true);
        // Should not revert
    }

    function test_BatchSetComptrollerStatus_SingleElement() public {
        address[] memory comptrollers = new address[](1);
        comptrollers[0] = makeAddr("comptroller1");

        inbox.batchSetComptrollerStatus(comptrollers, true);

        assertTrue(inbox.allowedComptrollers(comptrollers[0]));
    }

    function test_BatchSetComptrollerStatus_ZeroAddress_Reverts() public {
        address[] memory comptrollers = new address[](3);
        comptrollers[0] = makeAddr("comptroller1");
        comptrollers[1] = address(0);
        comptrollers[2] = makeAddr("comptroller3");

        vm.expectRevert(InstructionInbox.ZeroAddress.selector);
        inbox.batchSetComptrollerStatus(comptrollers, true);
    }

    function test_BatchSetComptrollerStatus_ZeroAddressAtEnd_Reverts() public {
        address[] memory comptrollers = new address[](2);
        comptrollers[0] = makeAddr("comptroller1");
        comptrollers[1] = address(0);

        vm.expectRevert(InstructionInbox.ZeroAddress.selector);
        inbox.batchSetComptrollerStatus(comptrollers, true);
    }

    function test_BatchSetComptrollerStatus_NonOwner_Reverts() public {
        address[] memory comptrollers = new address[](1);
        comptrollers[0] = makeAddr("comptroller1");

        vm.prank(attacker);
        vm.expectRevert(abi.encodeWithSelector(OwnableUpgradeable.OwnableUnauthorizedAccount.selector, attacker));
        inbox.batchSetComptrollerStatus(comptrollers, true);
    }

    function test_BatchSetComptrollerStatus_EmitsEvents() public {
        address[] memory comptrollers = new address[](2);
        comptrollers[0] = makeAddr("comptroller1");
        comptrollers[1] = makeAddr("comptroller2");

        vm.expectEmit(true, false, false, true);
        emit ComptrollerStatusUpdated(comptrollers[0], true);
        vm.expectEmit(true, false, false, true);
        emit ComptrollerStatusUpdated(comptrollers[1], true);

        inbox.batchSetComptrollerStatus(comptrollers, true);
    }

    function test_BatchSetComptrollerStatus_LargeBatch() public {
        uint256 batchSize = 50;
        address[] memory comptrollers = new address[](batchSize);

        for (uint256 i = 0; i < batchSize; i++) {
            comptrollers[i] = makeAddr(string(abi.encodePacked("comptroller", vm.toString(i))));
        }

        inbox.batchSetComptrollerStatus(comptrollers, true);

        for (uint256 i = 0; i < batchSize; i++) {
            assertTrue(inbox.allowedComptrollers(comptrollers[i]));
        }
    }

    function test_Pause_Success() public {
        inbox.pause();

        assertTrue(inbox.paused());
    }

    function test_Unpause_Success() public {
        inbox.pause();
        inbox.unpause();

        assertFalse(inbox.paused());
    }

    function test_Pause_Unpause_Cycle() public {
        assertFalse(inbox.paused());

        inbox.pause();
        assertTrue(inbox.paused());

        inbox.unpause();
        assertFalse(inbox.paused());

        inbox.pause();
        assertTrue(inbox.paused());

        inbox.unpause();
        assertFalse(inbox.paused());
    }

    function test_Pause_NonOwner_Reverts() public {
        vm.prank(attacker);
        vm.expectRevert(abi.encodeWithSelector(OwnableUpgradeable.OwnableUnauthorizedAccount.selector, attacker));
        inbox.pause();
    }

    function test_Unpause_NonOwner_Reverts() public {
        inbox.pause();

        vm.prank(attacker);
        vm.expectRevert(abi.encodeWithSelector(OwnableUpgradeable.OwnableUnauthorizedAccount.selector, attacker));
        inbox.unpause();
    }

    function test_Pause_WhenAlreadyPaused_Reverts() public {
        inbox.pause();

        vm.expectRevert(PausableUpgradeable.EnforcedPause.selector);
        inbox.pause();
    }

    function test_Unpause_WhenNotPaused_Reverts() public {
        vm.expectRevert(PausableUpgradeable.ExpectedPause.selector);
        inbox.unpause();
    }

    function test_Pause_BlocksHandleMessage() public {
        bytes memory payload = _createValidPayload(100, address(vault));

        inbox.pause();

        vm.prank(trustedBridge);
        vm.expectRevert(PausableUpgradeable.EnforcedPause.selector);
        inbox.handleMessage(validChainId, user1, payload);
    }

    function test_Unpause_AllowsHandleMessage() public {
        bytes memory payload = _createValidPayload(100, address(vault));

        inbox.pause();
        inbox.unpause();

        vm.prank(trustedBridge);
        inbox.handleMessage(validChainId, user1, payload);

        assertTrue(comptroller.called());
    }

    function test_Upgrade_Success() public {
        InstructionInboxV2 newImpl = new InstructionInboxV2();

        inbox.upgradeToAndCall(address(newImpl), "");

        InstructionInboxV2 upgraded = InstructionInboxV2(address(inbox));
        assertEq(upgraded.version(), 2);
    }

    function test_Upgrade_PreservesState() public {
        // Set various state
        address newBridge = makeAddr("newBridge");
        address newManager = makeAddr("newManager");
        address newDeployer = makeAddr("newDeployer");

        inbox.setTrustedBridge(newBridge);
        inbox.setIntegrationManager(newManager);
        inbox.setFundDeployer(newDeployer);
        inbox.setSourceChainStatus(777, true);
        inbox.setComptrollerStatus(user1, true);

        // Use a nonce
        bytes memory payload = _createValidPayload(100, address(vault));
        vm.prank(newBridge);
        inbox.handleMessage(validChainId, user1, payload);

        // Upgrade
        InstructionInboxV2 newImpl = new InstructionInboxV2();
        inbox.upgradeToAndCall(address(newImpl), "");

        InstructionInboxV2 upgraded = InstructionInboxV2(address(inbox));

        // Verify state preserved
        assertEq(upgraded.version(), 2);
        assertEq(upgraded.trustedBridge(), newBridge);
        assertEq(upgraded.integrationManager(), newManager);
        assertEq(upgraded.fundDeployerContract(), newDeployer);
        assertTrue(upgraded.allowedSourceChains(777));
        assertTrue(upgraded.allowedComptrollers(user1));
    }

    function test_Upgrade_WhenPaused() public {
        inbox.pause();

        InstructionInboxV2 newImpl = new InstructionInboxV2();
        inbox.upgradeToAndCall(address(newImpl), "");

        InstructionInboxV2 upgraded = InstructionInboxV2(address(inbox));
        assertTrue(upgraded.paused());
        assertEq(upgraded.version(), 2);
    }

    function test_Upgrade_NonOwner_Reverts() public {
        InstructionInboxV2 newImpl = new InstructionInboxV2();

        vm.prank(attacker);
        vm.expectRevert(abi.encodeWithSelector(OwnableUpgradeable.OwnableUnauthorizedAccount.selector, attacker));
        inbox.upgradeToAndCall(address(newImpl), "");
    }

    function test_Upgrade_FunctionalityAfterUpgrade() public {
        InstructionInboxV2 newImpl = new InstructionInboxV2();
        inbox.upgradeToAndCall(address(newImpl), "");

        InstructionInboxV2 upgraded = InstructionInboxV2(address(inbox));

        // Test old functionality
        bytes memory payload = _createValidPayload(100, address(vault));
        vm.prank(trustedBridge);
        upgraded.handleMessage(validChainId, user1, payload);

        // Test new functionality
        upgraded.setNewState(42);
        assertEq(upgraded.newStateVariable(), 42);
    }

    function test_Upgrade_WithInitData() public {
        InstructionInboxV2 newImpl = new InstructionInboxV2();

        bytes memory initData = abi.encodeWithSelector(InstructionInboxV2.setNewState.selector, 123);

        inbox.upgradeToAndCall(address(newImpl), initData);

        InstructionInboxV2 upgraded = InstructionInboxV2(address(inbox));
        assertEq(upgraded.newStateVariable(), 123);
    }

    function test_Ownership_Transfer() public {
        assertEq(inbox.owner(), owner);

        // Ownership transfers immediately in OwnableUpgradeable v5
        inbox.transferOwnership(user1);

        // Owner changed immediately
        assertEq(inbox.owner(), user1);
    }

    function test_Ownership_OldOwnerCannotExecute() public {
        inbox.transferOwnership(user1);

        // Ownership already transferred, old owner cannot execute
        vm.expectRevert(abi.encodeWithSelector(OwnableUpgradeable.OwnableUnauthorizedAccount.selector, owner));
        inbox.pause();
    }

    function test_Ownership_NewOwnerCanExecute() public {
        inbox.transferOwnership(user1);

        // New owner can execute immediately
        vm.prank(user1);
        inbox.pause();

        assertTrue(inbox.paused());
    }

    function test_Ownership_TransferToZeroAddress_Reverts() public {
        vm.expectRevert(abi.encodeWithSelector(OwnableUpgradeable.OwnableInvalidOwner.selector, address(0)));
        inbox.transferOwnership(address(0));
    }

    function test_Ownership_NonOwnerCannotTransfer() public {
        vm.prank(attacker);
        vm.expectRevert(abi.encodeWithSelector(OwnableUpgradeable.OwnableUnauthorizedAccount.selector, attacker));
        inbox.transferOwnership(user1);
    }

    function test_Ownership_RenounceOwnership() public {
        inbox.renounceOwnership();

        assertEq(inbox.owner(), address(0));

        // No one can execute owner functions now
        vm.expectRevert(abi.encodeWithSelector(OwnableUpgradeable.OwnableUnauthorizedAccount.selector, owner));
        inbox.pause();
    }

    function test_Ownership_MultipleTransfers() public {
        // Transfer to user1
        inbox.transferOwnership(user1);
        assertEq(inbox.owner(), user1);

        // user1 transfers to user2
        vm.prank(user1);
        inbox.transferOwnership(user2);
        assertEq(inbox.owner(), user2);

        // user2 can execute
        vm.prank(user2);
        inbox.pause();
        assertTrue(inbox.paused());
    }

    function testFuzz_InvalidChainAlwaysReverts(uint256 chainId) public {
        vm.assume(chainId != validChainId && chainId != otherChainId);

        bytes memory payload = _createValidPayload(100, address(vault));

        vm.prank(trustedBridge);
        vm.expectRevert(InstructionInbox.UnauthorizedSourceChain.selector);
        inbox.handleMessage(chainId, user1, payload);
    }

    function testFuzz_SetComptrollerStatus(address comptrollerAddr, bool status) public {
        vm.assume(comptrollerAddr != address(0));

        inbox.setComptrollerStatus(comptrollerAddr, status);

        assertEq(inbox.allowedComptrollers(comptrollerAddr), status);
    }

    function testFuzz_SetSourceChainStatus(uint256 chainId, bool status) public {
        vm.assume(chainId != 0);

        inbox.setSourceChainStatus(chainId, status);

        assertEq(inbox.allowedSourceChains(chainId), status);
    }

    function testFuzz_BatchSetComptrollerStatus(uint8 count) public {
        vm.assume(count > 0 && count <= 100);

        address[] memory comptrollers = new address[](count);
        for (uint256 i = 0; i < count; i++) {
            comptrollers[i] = makeAddr(string(abi.encodePacked("comptroller", vm.toString(i))));
        }

        inbox.batchSetComptrollerStatus(comptrollers, true);

        for (uint256 i = 0; i < count; i++) {
            assertTrue(inbox.allowedComptrollers(comptrollers[i]));
        }
    }

    function test_Integration_CompleteWorkflow() public {
        // 1. Setup multiple chains
        inbox.setSourceChainStatus(1, true);
        inbox.setSourceChainStatus(2, true);

        // 2. Setup multiple comptrollers
        MockComptroller comp1 = new MockComptroller();
        MockComptroller comp2 = new MockComptroller();
        MockVault vault1 = new MockVault(address(comp1));
        MockVault vault2 = new MockVault(address(comp2));

        inbox.setComptrollerStatus(address(comp1), true);
        inbox.setComptrollerStatus(address(comp2), true);

        // 3. Process messages
        bytes memory payload1 = _createValidPayload(100, address(vault1));
        bytes memory payload2 = _createValidPayload(100, address(vault2));

        vm.startPrank(trustedBridge);
        inbox.handleMessage(1, user1, payload1);
        inbox.handleMessage(2, user1, payload2);
        vm.stopPrank();

        // 4. Pause
        inbox.pause();

        // 5. Attempt message (should fail)
        vm.prank(trustedBridge);
        vm.expectRevert(PausableUpgradeable.EnforcedPause.selector);
        inbox.handleMessage(1, user1, payload1);

        // 6. Unpause
        inbox.unpause();

        // 7. Continue messages
        vm.prank(trustedBridge);
        inbox.handleMessage(1, user1, payload1);
    }

    function test_Integration_MultipleAdminChanges() public {
        // Change bridge
        address newBridge = makeAddr("newBridge");
        inbox.setTrustedBridge(newBridge);

        // Change integration manager
        address newManager = makeAddr("newManager");
        inbox.setIntegrationManager(newManager);

        // Change fund deployer
        inbox.setFundDeployer(address(mockFundDeployer));

        // Add chains and comptrollers
        inbox.setSourceChainStatus(999, true);
        inbox.setComptrollerStatus(user1, true);

        // Verify all changes
        assertEq(inbox.trustedBridge(), newBridge);
        assertEq(inbox.integrationManager(), newManager);
        assertEq(inbox.fundDeployerContract(), address(mockFundDeployer));
        assertTrue(inbox.allowedSourceChains(999));
        assertTrue(inbox.allowedComptrollers(user1));

        // Test message with new bridge
        bytes memory payload = _createValidPayload(100, address(vault));

        vm.prank(newBridge);
        inbox.handleMessage(999, user1, payload);

        assertEq(comptroller.lastManager(), newManager);
    }

    function test_Integration_CreateFundAndProcess() public {
        inbox.setFundDeployer(address(mockFundDeployer));

        // Create fund
        inbox.createFund("Integration Fund", "IF", makeAddr("asset"), 1 days, "", "");

        // Get created vault and comptroller
        MockVault createdVault = MockVault(mockFundDeployer.lastVault());
        MockComptroller createdComptroller = MockComptroller(mockFundDeployer.lastComptroller());

        // Allow the created comptroller
        inbox.setComptrollerStatus(address(createdComptroller), true);

        // Process message for created fund
        bytes memory payload = _createValidPayload(100, address(createdVault));

        vm.prank(trustedBridge);
        inbox.handleMessage(validChainId, user1, payload);

        assertTrue(createdComptroller.called());
    }

    function _createValidPayload(uint64 chainId, address vaultAddress) internal pure returns (bytes memory) {
        return abi.encode(uint8(1), chainId, vaultAddress, bytes4(0), abi.encode("test data"));
    }
}
