// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import 'forge-std/Test.sol';

import {AaveV4Arc} from 'aave-address-book/AaveV4Arc.sol';
import {HubEngine} from 'aave-v4/config-engine/libraries/HubEngine.sol';
import {SpokeEngine} from 'aave-v4/config-engine/libraries/SpokeEngine.sol';
import {TokenizationSpokeDeployer} from 'aave-v4/config-engine/libraries/TokenizationSpokeDeployer.sol';

import {RiskSteward, IRiskSteward} from 'src/RiskSteward.sol';
import {RiskStewardConfigs} from 'scripts/deploy/RiskStewardConfigs.sol';
import {TempoAddresses} from 'scripts/networks/TempoAddresses.sol';
import {
  DeployTempo,
  ConfigureTempo,
  TempoRiskStewardScript
} from 'scripts/deploy/DeployRiskStewardTempo.s.sol';

abstract contract DeployRiskStewardTempoTestBase is Test {
  DeployTempo internal deployScript;
  ConfigureTempo internal configureScript;

  function setUp() public {
    // forge creates the libraries the test links at these same addresses and carries them into forks
    vm.revokePersistent(TempoAddresses.HUB_ENGINE);
    vm.revokePersistent(TempoAddresses.SPOKE_ENGINE);
    vm.revokePersistent(TempoAddresses.TOKENIZATION_SPOKE_DEPLOYER);
    vm.createSelectFork(vm.rpcUrl('tempo'), 54263000);

    deployScript = new DeployTempo();
    configureScript = new ConfigureTempo();
  }
}

/// forge-config: default.networks.network = "tempo"
/// forge-config: default.sender = "0x26D595DdDbAd81Bf976eF6f24686a12A800b141F"
contract DeployRiskStewardTempoTest is DeployRiskStewardTempoTestBase {
  // Tempo caps a transaction at 30M gas and the runs use `--gas-estimate-multiplier 105`. The gas
  // measured here leaves out the intrinsic gas of the transaction.
  uint256 internal constant MAX_CREATION_GAS = (uint256(30_000_000) * 100) / 105;

  // keccak256 of the runtime code at the library addresses, equal on Ethereum, Avalanche, Base and Arc
  bytes32 internal constant HUB_ENGINE_CODE_HASH =
    0x0dcfeb2e44bc85f8e2f75e8d5eb34888019e4f20e7cd526ddab2d3e4761c5246;
  bytes32 internal constant SPOKE_ENGINE_CODE_HASH =
    0x53400310d206c3ca80122f538c123c6823d383e3c2d293aa286658bcde306b12;
  bytes32 internal constant TOKENIZATION_SPOKE_DEPLOYER_CODE_HASH =
    0x5244412a2be9bf5a6247ce8e57fee2660023c576d5c0011d93ea40d9eaaaa7c8;

  // keccak256 of the runtime code of `AaveV4Arc.RISK_STEWARD`
  bytes32 internal constant ARC_RISK_STEWARD_CODE_HASH =
    0xbe9c228c54ad3bc4c17bc11003f874b7e59401222d17e86d9414e92381b60e90;
  uint256 internal constant RISK_COUNCIL_IMMUTABLE_REFERENCES = 10;

  function test_libraries() public {
    assertEq(address(HubEngine), TempoAddresses.HUB_ENGINE);
    assertEq(address(SpokeEngine), TempoAddresses.SPOKE_ENGINE);
    assertEq(address(TokenizationSpokeDeployer), TempoAddresses.TOKENIZATION_SPOKE_DEPLOYER);

    _deployLibraries();
  }

  function test_deploy() public {
    _deployLibraries();
    uint64 deployerNonce = vm.getNonce(TempoAddresses.DEPLOYER);

    uint256 gasBefore = gasleft();
    RiskSteward riskSteward = RiskSteward(deployScript.run());
    assertLt(gasBefore - gasleft(), MAX_CREATION_GAS);

    assertEq(
      address(riskSteward),
      vm.computeCreateAddress({deployer: TempoAddresses.DEPLOYER, nonce: deployerNonce})
    );
    assertEq(riskSteward.RISK_COUNCIL(), TempoAddresses.RISK_COUNCIL);
    assertEq(riskSteward.owner(), TempoAddresses.DEPLOYER);
    assertEq(riskSteward.pendingOwner(), address(0));

    bytes memory code = address(riskSteward).code;
    assertEq(
      _replace({code: code, from: TempoAddresses.RISK_COUNCIL, to: AaveV4Arc.RISK_COUNCIL}),
      RISK_COUNCIL_IMMUTABLE_REFERENCES
    );
    assertEq(keccak256(code), ARC_RISK_STEWARD_CODE_HASH);
  }

  function test_deploy_revertsWith_NoCode_riskCouncil() public {
    vm.etch(TempoAddresses.RISK_COUNCIL, '');

    vm.expectRevert(
      abi.encodeWithSelector(TempoRiskStewardScript.NoCode.selector, TempoAddresses.RISK_COUNCIL)
    );
    deployScript.run();
  }

  function test_configure() public {
    _deployLibraries();
    RiskSteward riskSteward = RiskSteward(deployScript.run());
    _etchConfigurators();

    configureScript.run(riskSteward);

    IRiskSteward.Config memory config = riskSteward.getConfig();
    _assertEq(
      config,
      RiskStewardConfigs.defaultConfig({
        hubConfigurator: TempoAddresses.HUB_CONFIGURATOR,
        spokeConfigurator: TempoAddresses.SPOKE_CONFIGURATOR
      })
    );
    _assertEq(config, _arcConfig());
    assertEq(riskSteward.RISK_COUNCIL(), TempoAddresses.RISK_COUNCIL);
    assertEq(riskSteward.owner(), TempoAddresses.DEPLOYER);
    assertEq(riskSteward.pendingOwner(), TempoAddresses.V4_SECURITY_COUNCIL_EXECUTOR);
  }

  function test_configure_revertsWith_NoCode_riskSteward() public {
    _etchConfigurators();
    address riskSteward = makeAddr('riskSteward');

    vm.expectRevert(abi.encodeWithSelector(TempoRiskStewardScript.NoCode.selector, riskSteward));
    configureScript.run(RiskSteward(riskSteward));
  }

  function test_configure_revertsWith_UnexpectedRiskCouncil() public {
    _etchConfigurators();
    address riskCouncil = makeAddr('riskCouncil');
    RiskSteward riskSteward = new RiskSteward({
      riskCouncil_: riskCouncil,
      initialOwner_: TempoAddresses.DEPLOYER
    });

    vm.expectRevert(
      abi.encodeWithSelector(ConfigureTempo.UnexpectedRiskCouncil.selector, riskCouncil)
    );
    configureScript.run(riskSteward);
  }

  function test_configure_revertsWith_UnexpectedOwner() public {
    RiskSteward riskSteward = RiskSteward(deployScript.run());
    _etchConfigurators();
    configureScript.run(riskSteward);
    vm.prank(TempoAddresses.V4_SECURITY_COUNCIL_EXECUTOR);
    riskSteward.acceptOwnership();

    vm.expectRevert(
      abi.encodeWithSelector(
        ConfigureTempo.UnexpectedOwner.selector,
        TempoAddresses.V4_SECURITY_COUNCIL_EXECUTOR
      )
    );
    configureScript.run(riskSteward);
  }

  function test_configure_revertsWith_NoCode_hubConfigurator() public {
    RiskSteward riskSteward = RiskSteward(deployScript.run());

    vm.expectRevert(
      abi.encodeWithSelector(
        TempoRiskStewardScript.NoCode.selector,
        address(TempoAddresses.HUB_CONFIGURATOR)
      )
    );
    configureScript.run(riskSteward);
  }

  function test_configure_revertsWith_NoCode_spokeConfigurator() public {
    RiskSteward riskSteward = RiskSteward(deployScript.run());
    vm.etch(address(TempoAddresses.HUB_CONFIGURATOR), hex'00');

    vm.expectRevert(
      abi.encodeWithSelector(
        TempoRiskStewardScript.NoCode.selector,
        address(TempoAddresses.SPOKE_CONFIGURATOR)
      )
    );
    configureScript.run(riskSteward);
  }

  // same order as forge, which creates a library after the libraries it links
  function _deployLibraries() internal {
    _deployLibrary({
      creationCode: type(SpokeEngine).creationCode,
      expected: TempoAddresses.SPOKE_ENGINE,
      expectedCodeHash: SPOKE_ENGINE_CODE_HASH
    });
    _deployLibrary({
      creationCode: type(TokenizationSpokeDeployer).creationCode,
      expected: TempoAddresses.TOKENIZATION_SPOKE_DEPLOYER,
      expectedCodeHash: TOKENIZATION_SPOKE_DEPLOYER_CODE_HASH
    });
    _deployLibrary({
      creationCode: type(HubEngine).creationCode,
      expected: TempoAddresses.HUB_ENGINE,
      expectedCodeHash: HUB_ENGINE_CODE_HASH
    });
  }

  function _deployLibrary(
    bytes memory creationCode,
    address expected,
    bytes32 expectedCodeHash
  ) internal {
    assertEq(expected.code.length, 0);

    uint256 gasBefore = gasleft();
    (bool success, bytes memory deployed) = CREATE2_FACTORY.call(
      abi.encodePacked(bytes32(0), creationCode)
    );
    assertLt(gasBefore - gasleft(), MAX_CREATION_GAS);

    assertTrue(success);
    assertEq(address(bytes20(deployed)), expected);
    assertEq(expected.codehash, expectedCodeHash);
  }

  // the configurators are not deployed on Tempo at the fork block
  function _etchConfigurators() internal {
    vm.etch(address(TempoAddresses.HUB_CONFIGURATOR), hex'00');
    vm.etch(address(TempoAddresses.SPOKE_CONFIGURATOR), hex'00');
  }

  function _replace(
    bytes memory code,
    address from,
    address to
  ) internal pure returns (uint256 count) {
    for (uint256 i; i + 20 <= code.length; ++i) {
      address current;
      assembly ('memory-safe') {
        current := shr(96, mload(add(add(code, 0x20), i)))
      }
      if (current != from) continue;
      for (uint256 j; j < 20; ++j) {
        code[i + j] = bytes20(to)[j];
      }
      ++count;
      i += 19;
    }
  }

  // `getConfig()` of `AaveV4Arc.RISK_STEWARD` at Arc block 36809179, with the Tempo configurators
  function _arcConfig() internal pure returns (IRiskSteward.Config memory) {
    return
      IRiskSteward.Config({
        hub: IRiskSteward.HubConfig({
          configurator: TempoAddresses.HUB_CONFIGURATOR,
          rate: IRiskSteward.HubRateConfig({
            optimalUsageRatio: _param({minDelay: 129600, maxPercentChange: 300, relative: false}),
            baseDrawnRate: _param({minDelay: 129600, maxPercentChange: 300, relative: false}),
            rateGrowthBeforeOptimal: _param({
              minDelay: 129600,
              maxPercentChange: 300,
              relative: false
            }),
            rateGrowthAfterOptimal: _param({
              minDelay: 129600,
              maxPercentChange: 2000,
              relative: false
            })
          }),
          cap: IRiskSteward.HubCapConfig({
            addCap: _param({minDelay: 129600, maxPercentChange: 10000, relative: true}),
            drawCap: _param({minDelay: 129600, maxPercentChange: 10000, relative: true})
          })
        }),
        spoke: IRiskSteward.SpokeConfig({
          configurator: TempoAddresses.SPOKE_CONFIGURATOR,
          collateralRisk: _param({minDelay: 129600, maxPercentChange: 30000, relative: false}),
          dynamicUpdate: IRiskSteward.SpokeDynamicConfig({
            collateralFactor: _param({minDelay: 259200, maxPercentChange: 50, relative: false}),
            maxLiquidationBonus: _param({minDelay: 259200, maxPercentChange: 50, relative: false})
          }),
          dynamicAdd: IRiskSteward.SpokeDynamicConfig({
            collateralFactor: _param({minDelay: 259200, maxPercentChange: 500, relative: false}),
            maxLiquidationBonus: _param({minDelay: 259200, maxPercentChange: 50, relative: false})
          }),
          liquidation: IRiskSteward.SpokeLiquidationConfig({
            targetHealthFactor: _param({minDelay: 259200, maxPercentChange: 500, relative: true}),
            healthFactorForMaxBonus: _param({
              minDelay: 259200,
              maxPercentChange: 500,
              relative: true
            }),
            liquidationBonusFactor: _param({
              minDelay: 259200,
              maxPercentChange: 500,
              relative: false
            })
          })
        }),
        oracle: IRiskSteward.OracleConfig({
          priceCapLst: _param({minDelay: 259200, maxPercentChange: 500, relative: true}),
          priceCapStable: _param({minDelay: 259200, maxPercentChange: 50, relative: true}),
          discountRatePendle: _param({
            minDelay: 172800,
            maxPercentChange: 25000000000000000,
            relative: false
          })
        })
      });
  }

  function _param(
    uint40 minDelay,
    uint208 maxPercentChange,
    bool relative
  ) internal pure returns (IRiskSteward.RiskParamConfig memory) {
    return
      IRiskSteward.RiskParamConfig({
        minDelay: minDelay,
        maxPercentChange: maxPercentChange,
        isChangeRelative: relative
      });
  }

  function _assertEq(
    IRiskSteward.Config memory actual,
    IRiskSteward.Config memory expected
  ) internal pure {
    assertEq(address(actual.hub.configurator), address(expected.hub.configurator));
    _assertEq(actual.hub.rate.optimalUsageRatio, expected.hub.rate.optimalUsageRatio);
    _assertEq(actual.hub.rate.baseDrawnRate, expected.hub.rate.baseDrawnRate);
    _assertEq(actual.hub.rate.rateGrowthBeforeOptimal, expected.hub.rate.rateGrowthBeforeOptimal);
    _assertEq(actual.hub.rate.rateGrowthAfterOptimal, expected.hub.rate.rateGrowthAfterOptimal);
    _assertEq(actual.hub.cap.addCap, expected.hub.cap.addCap);
    _assertEq(actual.hub.cap.drawCap, expected.hub.cap.drawCap);

    assertEq(address(actual.spoke.configurator), address(expected.spoke.configurator));
    _assertEq(actual.spoke.collateralRisk, expected.spoke.collateralRisk);
    _assertEq(
      actual.spoke.dynamicUpdate.collateralFactor,
      expected.spoke.dynamicUpdate.collateralFactor
    );
    _assertEq(
      actual.spoke.dynamicUpdate.maxLiquidationBonus,
      expected.spoke.dynamicUpdate.maxLiquidationBonus
    );
    _assertEq(actual.spoke.dynamicAdd.collateralFactor, expected.spoke.dynamicAdd.collateralFactor);
    _assertEq(
      actual.spoke.dynamicAdd.maxLiquidationBonus,
      expected.spoke.dynamicAdd.maxLiquidationBonus
    );
    _assertEq(
      actual.spoke.liquidation.targetHealthFactor,
      expected.spoke.liquidation.targetHealthFactor
    );
    _assertEq(
      actual.spoke.liquidation.healthFactorForMaxBonus,
      expected.spoke.liquidation.healthFactorForMaxBonus
    );
    _assertEq(
      actual.spoke.liquidation.liquidationBonusFactor,
      expected.spoke.liquidation.liquidationBonusFactor
    );

    _assertEq(actual.oracle.priceCapLst, expected.oracle.priceCapLst);
    _assertEq(actual.oracle.priceCapStable, expected.oracle.priceCapStable);
    _assertEq(actual.oracle.discountRatePendle, expected.oracle.discountRatePendle);
  }

  function _assertEq(
    IRiskSteward.RiskParamConfig memory actual,
    IRiskSteward.RiskParamConfig memory expected
  ) internal pure {
    assertEq(actual.minDelay, expected.minDelay);
    assertEq(actual.maxPercentChange, expected.maxPercentChange);
    assertEq(actual.isChangeRelative, expected.isChangeRelative);
  }
}

/// forge-config: default.networks.network = "tempo"
contract DeployRiskStewardTempoUnexpectedBroadcasterTest is DeployRiskStewardTempoTestBase {
  function test_deploy_revertsWith_UnexpectedBroadcaster() public {
    vm.expectRevert(
      abi.encodeWithSelector(TempoRiskStewardScript.UnexpectedBroadcaster.selector, DEFAULT_SENDER)
    );
    deployScript.run();
  }

  function test_configure_revertsWith_UnexpectedBroadcaster() public {
    vm.expectRevert(
      abi.encodeWithSelector(TempoRiskStewardScript.UnexpectedBroadcaster.selector, DEFAULT_SENDER)
    );
    configureScript.run(RiskSteward(makeAddr('riskSteward')));
  }
}

contract DeployRiskStewardTempoChainIdTest is Test {
  function test_revertsWith_chainIdMismatch() public {
    vm.expectRevert('CHAIN_ID_MISMATCH');
    new DeployTempo();

    vm.expectRevert('CHAIN_ID_MISMATCH');
    new ConfigureTempo();
  }
}
