# Decentralized Fisheries Quota Exchange

A blockchain-based system for tokenized fisheries quotas with real-time vessel telemetry and compliance automation.

## Overview

The Decentralized Fisheries Quota Exchange leverages blockchain technology to create a transparent, efficient marketplace for fisheries quota management. By tokenizing quotas and integrating real-time vessel monitoring, this system ensures sustainable fishing practices while enabling flexible quota trading between fishing operations.

## Problem Statement

Traditional fisheries quota systems face several challenges:
- **Inflexible allocation**: Fixed quotas don't adapt to changing fishing patterns
- **Compliance monitoring**: Manual verification of catch limits and bycatch is resource-intensive
- **Market inefficiency**: Limited liquidity and high transaction costs in quota transfers
- **Data opacity**: Lack of real-time visibility into quota utilization and vessel activities

## Solution

This project implements three core smart contracts that work together to solve these challenges:

### 1. Quota Token Contract
ERC-1155 style quota tokens with seasonal issuance and burn-on-landing mechanics:
- **Seasonal issuance**: Quotas are minted at the beginning of each fishing season
- **Species-specific tokens**: Different token IDs represent quotas for different fish species
- **Burn on landing**: Tokens are automatically burned when catch is landed and verified
- **Transferable**: Quotas can be traded between licensed fishing operators

### 2. VMS Compliance Oracle Contract
Vessel Monitoring System oracle that enforces geofencing and bycatch rules:
- **Real-time telemetry**: Integrates with vessel GPS and monitoring equipment
- **Geofencing**: Enforces fishing boundaries and protected areas
- **Bycatch tracking**: Monitors and enforces bycatch limits per species
- **Automated compliance**: Flags violations and can lock quota usage for non-compliant vessels

### 3. Peer Market Auction Contract
Dutch and sealed-bid auctions for quota reallocation:
- **Dutch auctions**: Price descends over time until a buyer accepts
- **Sealed-bid auctions**: Confidential bidding with highest bidder winning
- **Peer-to-peer trading**: Direct quota transfers between verified operators
- **Price discovery**: Market-driven pricing for quota allocation efficiency

## Technical Architecture

### Technology Stack
- **Smart Contract Language**: Clarity
- **Development Framework**: Clarinet
- **Blockchain**: Stacks blockchain
- **Token Standard**: SIP-013 (Semi-Fungible Tokens)

### Key Features
- **Immutable audit trail**: All quota transactions recorded on-chain
- **Automated compliance**: Smart contract enforcement of fishing regulations
- **Transparent pricing**: Public auction mechanisms for quota trading
- **Real-time monitoring**: Integration with vessel monitoring systems
- **Seasonal lifecycle**: Automated quota issuance and expiration

## Use Cases

### For Fishing Operators
- Trade excess quotas with other operators
- Access real-time quota balances
- Automated compliance reporting
- Flexible resource allocation

### For Regulators
- Real-time oversight of quota utilization
- Automated enforcement of fishing limits
- Transparent audit trails
- Data-driven policy decisions

### For Markets
- Efficient price discovery
- Liquid quota trading
- Reduced transaction costs
- Market transparency

## Getting Started

### Prerequisites
- Clarinet CLI installed
- Node.js and npm
- Git

### Installation

```bash
# Clone the repository
git clone https://github.com/uadam8401-lab/Decentralized-Fisheries-Quota-Exchange.git

# Navigate to project directory
cd Decentralized-Fisheries-Quota-Exchange

# Install dependencies
npm install

# Check contracts
clarinet check
```

### Running Tests

```bash
# Run all tests
npm test

# Run specific contract tests
clarinet test tests/quota-token_test.ts
```

## Contract Descriptions

### quota-token.clar
Manages the lifecycle of quota tokens including minting, transferring, and burning. Implements seasonal issuance patterns and species-specific quota management.

### vms-compliance-oracle.clar
Receives and processes vessel monitoring data, enforces geographical restrictions, tracks bycatch, and maintains compliance status for all registered vessels.

### peer-market-auction.clar
Facilitates quota trading through multiple auction mechanisms including Dutch auctions, sealed-bid auctions, and direct peer-to-peer transfers.

## Roadmap

- **Phase 1**: Core contract development and testing
- **Phase 2**: VMS integration and oracle development
- **Phase 3**: User interface and vessel operator onboarding
- **Phase 4**: Regulatory compliance framework
- **Phase 5**: Multi-region expansion

## Contributing

Contributions are welcome! Please read our contributing guidelines before submitting pull requests.

## License

MIT License - see LICENSE file for details

## Contact

For questions or support, please open an issue on GitHub.

## Acknowledgments

This project aims to support sustainable fisheries management through blockchain technology, contributing to ocean conservation and economic efficiency in the fishing industry.
