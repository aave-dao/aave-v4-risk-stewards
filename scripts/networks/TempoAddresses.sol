// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {IHubConfigurator} from 'aave-v4/hub/interfaces/IHubConfigurator.sol';
import {ISpokeConfigurator} from 'aave-v4/spoke/interfaces/ISpokeConfigurator.sol';

/// @title TempoAddresses
/// @author Aave Labs
/// @notice Tempo addresses of the `RiskSteward` deployment. The pinned address book predates
/// Tempo.
library TempoAddresses {
  uint256 internal constant CHAIN_ID = 4217;

  address internal constant DEPLOYER = 0x26D595DdDbAd81Bf976eF6f24686a12A800b141F;

  address internal constant RISK_COUNCIL = 0x2D076d4715b34DB795F9E0F3440DBB8a40177a6B;

  address internal constant V4_SECURITY_COUNCIL_EXECUTOR =
    0x74516924b6385F7F2290c5d8edd809aFeAe88429;

  // CREATE2 addresses of the Tempo V4 deployment.
  IHubConfigurator internal constant HUB_CONFIGURATOR = IHubConfigurator(
    0xBc4aF653F60Ca0be24AcB34A8738dFeA65c4d55E
  );
  ISpokeConfigurator internal constant SPOKE_CONFIGURATOR = ISpokeConfigurator(
    0x5c3ffB984c2eea678E0457f9F1403B8052caBb69
  );

  // CREATE2 addresses of the steward's libraries, the same as on Ethereum, Avalanche, Base and Arc.
  address internal constant HUB_ENGINE = 0x12cBDC296493525855F23A8F21D17d380e598D13;
  address internal constant SPOKE_ENGINE = 0xba9775e807d138a4e9183dBDf8c43299359EB38B;
  address internal constant TOKENIZATION_SPOKE_DEPLOYER =
    0x1FDb845FA5fA0f7405A51F12E498F65A7fA4e4E4;
}
