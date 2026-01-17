// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title Types for CryptoVentures DAO Governance
/// @author CryptoVentures DAO
/// @notice Shared enums and structs used by governance and treasury contracts
library Types {
    /// @notice Proposal types for different risk tiers
    enum ProposalType {
        HighConviction,
        Experimental,
        Operational
    }

    /// @notice Lifecycle states of a proposal
    enum ProposalState {
        Pending,
        Active,
        Defeated,
        Queued,
        Cancelled,
        Executed
    }

    /// @notice Vote choice options
    enum VoteChoice {
        Abstain,
        Against,
        For
    }

    /// @notice Treasury category mapping (mirrors ProposalType)
    enum Category {
        HighConviction,
        Experimental,
        Operational
    }

    /// @notice Core data for a proposal
    struct Proposal {
        uint256 id;
        address proposer;
        address recipient;
        uint256 amount;
        ProposalType pType;
        ProposalState state;
        uint256 createdAt;
        uint256 votingStart;
        uint256 votingEnd;
        uint256 forVotes;
        uint256 againstVotes;
        uint256 abstainVotes;
        uint256 queueTime;
        uint256 executeEta;
        uint256 quorumPowerSnapshot; // snapshot of total voting power at activation
        string description;
    }
}
