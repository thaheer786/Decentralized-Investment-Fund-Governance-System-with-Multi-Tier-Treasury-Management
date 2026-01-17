// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Types} from "./Types.sol";

/// @title IGovernance interface for CryptoVentures DAO
/// @notice Interface to interact with governance contract
interface IGovernance {
    /// @notice Emitted when a proposal is created
    event ProposalCreated(
        uint256 indexed id,
        address indexed proposer,
        address indexed recipient,
        uint256 amount,
        Types.ProposalType pType,
        string description
    );

    /// @notice Emitted when voting starts on a proposal
    event ProposalActivated(uint256 indexed id, uint256 votingStart, uint256 votingEnd, uint256 quorumPowerSnapshot);

    /// @notice Emitted when a proposal is queued for execution
    event ProposalQueued(uint256 indexed id, uint256 executeEta);

    /// @notice Emitted when a proposal execution is cancelled during timelock
    event ProposalCancelled(uint256 indexed id);

    /// @notice Emitted when a proposal is executed
    event ProposalExecuted(uint256 indexed id, address indexed recipient, uint256 amount);

    /// @notice Emitted when a vote is cast
    event VoteCast(uint256 indexed id, address indexed voter, Types.VoteChoice choice, uint256 votingPower);

    /// @notice Emitted when delegation changes
    event DelegationChanged(address indexed delegator, address indexed fromDelegate, address indexed toDelegate);

    /// @notice Create a new proposal (enters Pending state)
    function createProposal(
        address recipient,
        uint256 amount,
        Types.ProposalType pType,
        string calldata description
    ) external returns (uint256 id);

    /// @notice Start voting period for a pending proposal
    function startVoting(uint256 id, uint256 votingDuration) external;

    /// @notice Cast a vote on an active proposal
    function castVote(uint256 id, Types.VoteChoice choice) external;

    /// @notice Queue an approved proposal for execution (sets timelock ETA)
    function queue(uint256 id) external;

    /// @notice Execute a queued proposal after timelock
    function execute(uint256 id) external;

    /// @notice Cancel a queued proposal during the timelock (guardian only)
    function cancel(uint256 id) external;

    /// @notice Set or revoke a delegate for the caller's voting power
    function setDelegate(address delegate) external;

    /// @notice Read the current voting power of a member (includes delegated-to power)
    function getVotingPower(address member) external view returns (uint256);

    /// @notice Read the current state of a proposal
    function getProposalState(uint256 id) external view returns (Types.ProposalState);
}
