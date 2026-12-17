// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {WithChainIdValidation} from 'solidity-utils/contracts/utils/ScriptUtils.sol';

import {HubEngine} from 'aave-v4/config-engine/libraries/HubEngine.sol';
import {SpokeEngine} from 'aave-v4/config-engine/libraries/SpokeEngine.sol';
import {TokenizationSpokeDeployer} from 'aave-v4/config-engine/libraries/TokenizationSpokeDeployer.sol';

import {RiskSteward} from 'src/RiskSteward.sol';
import {RiskStewardConfigs} from 'scripts/deploy/RiskStewardConfigs.sol';
import {TempoAddresses} from 'scripts/networks/TempoAddresses.sol';

// The pinned solidity-utils predates TempoScript.
abstract contract TempoScript is WithChainIdValidation {
  constructor() WithChainIdValidation(TempoAddresses.CHAIN_ID) {}
}

/// @title TempoRiskStewardScript
/// @author Aave Labs
/// @notice Base of the Tempo `RiskSteward` deployment. Tempo takes the gas limit of a transaction
/// from an estimate against live state, so a run only holds transactions that do not depend on
/// each other: `DeployTempo` creates, `ConfigureTempo` configures the created steward.
abstract contract TempoRiskStewardScript is TempoScript {
  error UnexpectedBroadcaster(address broadcaster);
  error NoCode(address target);

  function _deployer() internal view returns (address) {
    (, address broadcaster, ) = vm.readCallers();
    require(broadcaster == TempoAddresses.DEPLOYER, UnexpectedBroadcaster(broadcaster));
    return broadcaster;
  }

  function _requireCode(address target) internal view {
    require(target.code.length != 0, NoCode(target));
  }
}

/// @title DeployTempo
/// @author Aave Labs
/// @notice Creates the `RiskSteward` owned by the deployer. Forge creates the libraries the
/// steward links first, through the CREATE2 factory with salt zero.
// make deploy-account contract=scripts/deploy/DeployRiskStewardTempo.s.sol:DeployTempo chain=tempo account=${account} sender=${deployer}
contract DeployTempo is TempoRiskStewardScript {
  error UnexpectedLibrary(address predicted, address expected);

  function run() external returns (address) {
    address deployer = _deployer();
    _requireCode(TempoAddresses.RISK_COUNCIL);
    _requireLibrary({predicted: address(HubEngine), expected: TempoAddresses.HUB_ENGINE});
    _requireLibrary({predicted: address(SpokeEngine), expected: TempoAddresses.SPOKE_ENGINE});
    _requireLibrary({
      predicted: address(TokenizationSpokeDeployer),
      expected: TempoAddresses.TOKENIZATION_SPOKE_DEPLOYER
    });

    vm.startBroadcast(deployer);
    RiskSteward riskSteward = new RiskSteward({
      riskCouncil_: TempoAddresses.RISK_COUNCIL,
      initialOwner_: deployer
    });
    vm.stopBroadcast();

    return address(riskSteward);
  }

  function _requireLibrary(address predicted, address expected) internal pure {
    require(predicted == expected, UnexpectedLibrary(predicted, expected));
  }
}

/// @title ConfigureTempo
/// @author Aave Labs
/// @notice Sets the config of the `RiskSteward` created by `DeployTempo`, then starts the
/// ownership transfer to the V4 Security Council executor. `Ownable2Step` leaves it as pending
/// owner until it calls `acceptOwnership`.
// make deploy-account contract=scripts/deploy/DeployRiskStewardTempo.s.sol:ConfigureTempo chain=tempo account=${account} sender=${deployer} sig='run(address)' args=${riskSteward}
contract ConfigureTempo is TempoRiskStewardScript {
  error UnexpectedRiskCouncil(address riskCouncil);
  error UnexpectedOwner(address owner);

  function run(RiskSteward riskSteward) external {
    address deployer = _deployer();
    _requireCode(address(riskSteward));
    require(
      riskSteward.RISK_COUNCIL() == TempoAddresses.RISK_COUNCIL,
      UnexpectedRiskCouncil(riskSteward.RISK_COUNCIL())
    );
    require(riskSteward.owner() == deployer, UnexpectedOwner(riskSteward.owner()));
    _requireCode(address(TempoAddresses.HUB_CONFIGURATOR));
    _requireCode(address(TempoAddresses.SPOKE_CONFIGURATOR));

    vm.startBroadcast(deployer);
    riskSteward.setConfig(
      RiskStewardConfigs.defaultConfig({
        hubConfigurator: TempoAddresses.HUB_CONFIGURATOR,
        spokeConfigurator: TempoAddresses.SPOKE_CONFIGURATOR
      })
    );
    riskSteward.transferOwnership(TempoAddresses.V4_SECURITY_COUNCIL_EXECUTOR);
    vm.stopBroadcast();
  }
}
