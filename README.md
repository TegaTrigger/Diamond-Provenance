# Diamond Provenance Ledger Smart Contract

A Clarity smart contract that creates digital twins for rough diamonds using NFTs, enabling complete provenance tracking from rough stone to cut gems through an immutable blockchain record.

## Overview

The Diamond Provenance Ledger contract provides a comprehensive solution for tracking diamond provenance in the jewelry industry. Each diamond is represented as a unique NFT with complete metadata including GIA-standard grading, mine origin, and certification details. The contract's core innovation is the "splitting" process, where a single rough diamond NFT can be burned to mint multiple smaller cut diamond NFTs, maintaining complete parent-child relationships for full provenance tracking.

## Key Features

### 🔹 Digital Diamond Twins
- Each diamond is minted as a unique NFT with comprehensive metadata
- Supports both rough and cut diamonds with appropriate attributes
- GIA-standard color (D-Z) and clarity (FL to I3) grading compliance
- Mine origin tracking for ethical sourcing verification

### 🔹 Provenance Splitting
- Convert rough diamond NFTs into multiple cut diamond NFTs
- Maintains immutable parent-child relationships
- Weight conservation validation (child stones cannot exceed parent weight)
- Certified gemologist authorization required for splitting operations

### 🔹 Access Control
- Admin-controlled contract with secure administrative functions
- Whitelisted certified gemologists for diamond splitting operations
- Owner-only transfers with comprehensive validation

### 🔹 Data Integrity
- Comprehensive input validation for all parameters
- GIA standard compliance enforcement
- Prevention of invalid data storage
- Secure error handling throughout

## Contract Architecture

### Constants and Error Codes
- `ERR_UNAUTHORIZED (u100)` - Insufficient permissions
- `ERR_NOT_TOKEN_OWNER (u101)` - Caller not token owner
- `ERR_TOKEN_NOT_FOUND (u102)` - Token does not exist
- `ERR_GEMOLOGIST_NOT_FOUND (u103)` - Gemologist not whitelisted
- `ERR_TOKEN_NOT_ROUGH (u104)` - Token is not a rough diamond
- `ERR_INVALID_CHILD_DATA (u105)` - Invalid child stone data
- `ERR_WEIGHT_MISMATCH (u106)` - Child stones exceed parent weight
- `ERR_INVALID_PRINCIPAL (u110)` - Invalid principal address
- `ERR_INVALID_STRING (u111)` - Invalid string parameter
- `ERR_INVALID_TOKEN_ID (u112)` - Invalid token ID

### Data Structures

#### Diamond Metadata
```clarity
{
  parent-id: (optional uint),        // Parent diamond token ID (if split)
  is-rough: bool,                    // True for rough, false for cut diamonds
  carats: uint,                      // Diamond weight in carats
  color: (string-ascii 1),           // GIA color grade (D-Z)
  clarity: (string-ascii 4),         // GIA clarity grade (FL, IF, VVS1, etc.)
  mine-origin: (string-ascii 64),    // Mine of origin
  metadata-uri: (string-utf8 256)    // URI to additional metadata/reports
}
```

## Core Functions

### Administrative Functions

#### `set-contract-admin(new-admin: principal)`
Updates the contract administrator. Only current admin can call.

#### `add-gemologist(gemologist: principal)`
Adds a certified gemologist to the whitelist for splitting operations.

#### `remove-gemologist(gemologist: principal)`
Removes a gemologist from the whitelist.

### Diamond Operations

#### `mint-rough-diamond(owner, carats, color, clarity, mine-origin, metadata-uri)`
Mints a new NFT representing a rough diamond. Admin-only function.

**Parameters:**
- `owner: principal` - Initial owner of the diamond
- `carats: uint` - Weight in carats (must be > 0)
- `color: string-ascii 1` - GIA color grade (D-Z)
- `clarity: string-ascii 4` - GIA clarity grade
- `mine-origin: string-ascii 64` - Mine of origin
- `metadata-uri: string-utf8 256` - URI to additional data

#### `transfer(token-id, sender, recipient)`
Standard NFT transfer with validation.

#### `split-rough-diamond(rough-token-id, child-stones)`
Core functionality: splits a rough diamond into multiple cut stones.

**Parameters:**
- `rough-token-id: uint` - ID of the rough diamond to split
- `child-stones: list` - Up to 10 child stone specifications

**Requirements:**
- Caller must be token owner
- Contract caller must be whitelisted gemologist
- Token must be a rough diamond
- Total child weight ≤ parent weight
- All child data must be valid

**Process:**
1. Validates all preconditions
2. Burns the parent rough diamond NFT
3. Mints new child diamond NFTs with parent relationship
4. Returns list of new token IDs

### Read-Only Functions

#### `get-owner(token-id)`
Returns the owner of a specific diamond NFT.

#### `get-diamond-metadata(token-id)`
Returns complete metadata for a diamond.

#### `get-last-token-id()`
Returns the total number of diamonds minted.

#### `is-gemologist(principal)`
Checks if a principal is a whitelisted gemologist.

#### `get-contract-admin()`
Returns the current contract administrator.

#### `get-provenance-chain(token-id)`
Returns the parent diamond ID for provenance tracking.

#### `is-token-split(token-id)`
Checks if a diamond has been split (burned but metadata preserved).

## Usage Examples

### Minting a Rough Diamond
```clarity
;; Admin mints a rough diamond
(contract-call? .diamond-provenance-ledger mint-rough-diamond
  'SP1ABCDEF...     ;; owner
  u250             ;; 2.50 carats
  "H"              ;; color grade
  "VS1"            ;; clarity grade
  "Botswana Mine"  ;; mine origin
  "https://gia.edu/report/12345") ;; metadata URI
```

### Splitting a Rough Diamond
```clarity
;; Gemologist splits rough diamond into 3 cut stones
(contract-call? .diamond-provenance-ledger split-rough-diamond
  u1 ;; rough diamond token ID
  (list
    {carats: u75, color: "H", clarity: "VS1", metadata-uri: "https://cert.com/1"}
    {carats: u80, color: "H", clarity: "VS2", metadata-uri: "https://cert.com/2"}
    {carats: u85, color: "I", clarity: "SI1", metadata-uri: "https://cert.com/3"}))
```

### Querying Diamond Information
```clarity
;; Get diamond metadata
(contract-call? .diamond-provenance-ledger get-diamond-metadata u1)

;; Check provenance
(contract-call? .diamond-provenance-ledger get-provenance-chain u2)

;; Verify owner
(contract-call? .diamond-provenance-ledger get-owner u1)
```

## Validation Standards

### GIA Color Grades
Accepts standard GIA color grades: D, E, F, G, H, I, J, K, L, M, N, O, P, Q, R, S, T, U, V, W, X, Y, Z

### GIA Clarity Grades
Accepts standard GIA clarity grades: FL, IF, VVS1, VVS2, VS1, VS2, SI1, SI2, I1, I2, I3

### Input Validation
- All principals validated against zero addresses
- String parameters checked for appropriate length and content
- Numeric values validated for positive values where required
- Self-transfers prevented in transfer function

## Security Features

### Access Control
- Admin-only minting prevents unauthorized diamond creation
- Gemologist whitelist ensures only certified professionals can split diamonds
- Owner-only transfers maintain custody chain

### Data Integrity
- Comprehensive input validation prevents invalid data storage
- Weight conservation in splitting prevents value inflation
- Immutable provenance links maintain historical accuracy

### Error Handling
- Detailed error codes for precise failure diagnosis
- Graceful handling of edge cases
- Prevention of state corruption through validation

## Deployment Requirements

### Prerequisites
- Clarinet 0.31.1 or compatible
- Stacks blockchain testnet/mainnet access
- Administrative principal for contract deployment

### Environment Setup
1. Install Clarinet CLI
2. Initialize Clarinet project
3. Place contract in `contracts/` directory
4. Configure `Clarinet.toml` with appropriate settings

### Testing
```bash
# Check contract syntax
clarinet check

# Run unit tests
clarinet test

# Deploy to testnet
clarinet deploy --testnet
```

## Integration Guidelines

### For Diamond Miners
1. Deploy contract with mining company as admin
2. Mint rough diamonds as they are extracted
3. Transfer ownership to trading partners
4. Maintain off-chain documentation linked via metadata-uri

### For Diamond Cutters
1. Get added to gemologist whitelist
2. Receive rough diamond NFTs from suppliers
3. Use split function to create cut diamond NFTs
4. Transfer cut diamonds to jewelry manufacturers

### For Retailers
1. Verify diamond provenance using read-only functions
2. Display provenance chain to customers
3. Transfer diamonds during sales
4. Maintain custody chain documentation

## Technical Considerations

### Gas Optimization
- Efficient data structures minimize storage costs
- Batch operations where possible
- Minimal external calls reduce transaction complexity

### Scalability
- Support for up to 10 child stones per split operation
- Unlimited rough diamond minting capacity
- Efficient provenance querying

### Interoperability
- Standard NFT interface compatibility
- RESTful read-only function design
- Metadata URI standard compliance

## Future Enhancements

### Potential Upgrades
- Multi-level splitting (cut stones split into smaller pieces)
- Enhanced provenance chains with full genealogy tracking
- Integration with IoT devices for automated validation
- Cross-chain bridge compatibility

### Governance Considerations
- Multi-signature admin controls
- Decentralized gemologist certification
- Community-driven standard updates

## Support and Contribution

### Documentation
- Complete function reference in contract comments
- Type signatures for all public interfaces
- Error code documentation

### Community
- Open source development encouraged
- Industry standard compliance maintained
- Regular security audits recommended

## License

This contract is provided as-is for educational and commercial use. Ensure proper testing and auditing before production deployment.

## Changelog

### v1.0.0
- Initial contract implementation
- Core diamond minting and splitting functionality
- GIA standard compliance
- Comprehensive input validation
- Full provenance tracking capability