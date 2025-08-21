;; Contract: diamond-provenance-ledger
;;
;; Description: This contract creates a digital twin for rough diamonds using NFTs.
;; Each diamond is minted as a unique token with its core attributes. The contract
;; tracks ownership and, critically, allows for a "splitting" process where a
;; single large rough diamond NFT can be burned to mint multiple smaller, "child"
;; NFTs, each with its own new attributes, while maintaining a link to the
;; original parent stone. This provides a complete, immutable provenance record.

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Constants, Variables, and Errors
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_NOT_TOKEN_OWNER (err u101))
(define-constant ERR_TOKEN_NOT_FOUND (err u102))
(define-constant ERR_GEMOLOGIST_NOT_FOUND (err u103))
(define-constant ERR_TOKEN_NOT_ROUGH (err u104))
(define-constant ERR_INVALID_CHILD_DATA (err u105))
(define-constant ERR_WEIGHT_MISMATCH (err u106))
(define-constant ERR_TOKEN_IS_SPLIT (err u107))
(define-constant ERR_NFT_BURN_FAILED (err u108))
(define-constant ERR_NFT_MINT_FAILED (err u109))
(define-constant ERR_INVALID_PRINCIPAL (err u110))
(define-constant ERR_INVALID_STRING (err u111))
(define-constant ERR_INVALID_TOKEN_ID (err u112))

;; --- NFT Definition ---
(define-non-fungible-token diamond-twin uint)

;; --- Data Variables ---
(define-data-var last-token-id uint u0)
(define-data-var contract-admin principal CONTRACT_OWNER)

;; --- Data Maps ---
;; Whitelist of certified gemologists who can perform the split operation.
(define-map certified-gemologists principal bool)

;; Stores metadata for each diamond NFT.
(define-map diamond-metadata uint {
  parent-id: (optional uint),
  is-rough: bool,
  carats: uint,
  color: (string-ascii 1), ;; GIA color scale D-Z
  clarity: (string-ascii 4), ;; e.g., VVS1, SI2
  mine-origin: (string-ascii 64),
  metadata-uri: (string-utf8 256) ;; Link to GIA report, images, etc.
})

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Input Validation Helper Functions
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; @desc Validates that a principal is not the zero address
;; @param p: Principal to validate
;; @returns bool: True if valid
(define-private (is-valid-principal (p principal))
  (not (is-eq p 'SP000000000000000000002Q6VF78))
)

;; @desc Validates color grade (D-Z scale)
;; @param color: Color string to validate
;; @returns bool: True if valid
(define-private (is-valid-color (color (string-ascii 1)))
  (or (is-eq color "D") (is-eq color "E") (is-eq color "F") (is-eq color "G") 
      (is-eq color "H") (is-eq color "I") (is-eq color "J") (is-eq color "K")
      (is-eq color "L") (is-eq color "M") (is-eq color "N") (is-eq color "O")
      (is-eq color "P") (is-eq color "Q") (is-eq color "R") (is-eq color "S")
      (is-eq color "T") (is-eq color "U") (is-eq color "V") (is-eq color "W")
      (is-eq color "X") (is-eq color "Y") (is-eq color "Z"))
)

;; @desc Validates clarity grade
;; @param clarity: Clarity string to validate  
;; @returns bool: True if valid
(define-private (is-valid-clarity (clarity (string-ascii 4)))
  (or (is-eq clarity "FL") (is-eq clarity "IF") (is-eq clarity "VVS1") 
      (is-eq clarity "VVS2") (is-eq clarity "VS1") (is-eq clarity "VS2")
      (is-eq clarity "SI1") (is-eq clarity "SI2") (is-eq clarity "I1")
      (is-eq clarity "I2") (is-eq clarity "I3"))
)

;; @desc Validates mine origin string (non-empty, reasonable length)
;; @param mine: Mine origin string to validate
;; @returns bool: True if valid
(define-private (is-valid-mine-origin (mine (string-ascii 64)))
  (and (> (len mine) u0) (<= (len mine) u64))
)

;; @desc Validates metadata URI string (non-empty, reasonable length)
;; @param uri: URI string to validate
;; @returns bool: True if valid
(define-private (is-valid-metadata-uri (uri (string-utf8 256)))
  (and (> (len uri) u0) (<= (len uri) u256))
)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Administrative Functions
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; @desc Sets the contract administrator.
;; @param new-admin: The principal of the new administrator.
;; @returns (response bool uint)
(define-public (set-contract-admin (new-admin principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR_UNAUTHORIZED)
    (asserts! (is-valid-principal new-admin) ERR_INVALID_PRINCIPAL)
    (var-set contract-admin new-admin)
    (ok true)
  )
)

;; @desc Adds a new gemologist to the whitelist.
;; @param gemologist: The principal of the gemologist to add.
;; @returns (response bool uint)
(define-public (add-gemologist (gemologist principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR_UNAUTHORIZED)
    (asserts! (is-valid-principal gemologist) ERR_INVALID_PRINCIPAL)
    (map-set certified-gemologists gemologist true)
    (ok true)
  )
)

;; @desc Removes a gemologist from the whitelist.
;; @param gemologist: The principal of the gemologist to remove.
;; @returns (response bool uint)
(define-public (remove-gemologist (gemologist principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR_UNAUTHORIZED)
    (asserts! (is-valid-principal gemologist) ERR_INVALID_PRINCIPAL)
    (map-delete certified-gemologists gemologist)
    (ok true)
  )
)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Helper Functions for Diamond Operations
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; @desc Helper function for folding carat values
;; @param stone: Single stone data
;; @param acc: Accumulator for total carats
;; @returns uint: Updated accumulator
(define-private (add-carats (stone {carats: uint, color: (string-ascii 1), clarity: (string-ascii 4), metadata-uri: (string-utf8 256)}) (acc uint))
  (+ acc (get carats stone))
)

;; @desc Helper function to sum carats from child stones
;; @param stones: List of child stone data
;; @returns uint: Total carats
(define-private (sum-carats (stones (list 10 {carats: uint, color: (string-ascii 1), clarity: (string-ascii 4), metadata-uri: (string-utf8 256)})))
  (fold add-carats stones u0)
)

;; @desc Validates a single child stone data
;; @param stone: Child stone data to validate
;; @param acc: Accumulator (true if all previous stones were valid)
;; @returns bool: True if this stone and all previous are valid
(define-private (validate-single-child-stone 
    (stone {carats: uint, color: (string-ascii 1), clarity: (string-ascii 4), metadata-uri: (string-utf8 256)}) 
    (acc bool)
  )
  (and acc
       (> (get carats stone) u0)
       (is-valid-color (get color stone))
       (is-valid-clarity (get clarity stone))
       (is-valid-metadata-uri (get metadata-uri stone)))
)

;; @desc Validates a list of child stone data
;; @param stones: List of child stone data to validate
;; @returns bool: True if all stones are valid
(define-private (validate-child-stones (stones (list 10 {carats: uint, color: (string-ascii 1), clarity: (string-ascii 4), metadata-uri: (string-utf8 256)})))
  (fold validate-single-child-stone stones true)
)

;; @desc Helper function for folding child stone creation
;; @param child-data: Stone data for the child
;; @param acc: Accumulator containing context and token list
;; @returns updated accumulator
(define-private (mint-child-stone-fold 
    (child-data {carats: uint, color: (string-ascii 1), clarity: (string-ascii 4), metadata-uri: (string-utf8 256)})
    (acc {owner: principal, parent-id: uint, tokens: (list 10 uint)})
  )
  (let (
    (owner (get owner acc))
    (parent-id (get parent-id acc))
    (current-tokens (get tokens acc))
    (new-token-id (+ (var-get last-token-id) u1))
    (parent-metadata (unwrap-panic (map-get? diamond-metadata parent-id)))
    (parent-origin (get mine-origin parent-metadata))
  )
    (unwrap-panic (nft-mint? diamond-twin new-token-id owner))
    (map-set diamond-metadata new-token-id {
      parent-id: (some parent-id),
      is-rough: false,
      carats: (get carats child-data),
      color: (get color child-data),
      clarity: (get clarity child-data),
      mine-origin: parent-origin,
      metadata-uri: (get metadata-uri child-data)
    })
    (var-set last-token-id new-token-id)
    {
      owner: owner,
      parent-id: parent-id,
      tokens: (unwrap-panic (as-max-len? (append current-tokens new-token-id) u10))
    }
  )
)

;; @desc Helper function to mint multiple child stones using fold
;; @param owner: Owner of the new stones
;; @param parent-id: Parent token ID
;; @param stones: List of stone data
;; @returns (list 10 uint): List of new token IDs
(define-private (mint-child-stones 
    (owner principal) 
    (parent-id uint) 
    (stones (list 10 {carats: uint, color: (string-ascii 1), clarity: (string-ascii 4), metadata-uri: (string-utf8 256)}))
  )
  (get tokens (fold mint-child-stone-fold stones {owner: owner, parent-id: parent-id, tokens: (list)}))
)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Core NFT and Provenance Functions
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; @desc Mints a new NFT for a rough diamond. Can only be called by the admin.
;; @param owner: The initial owner of the diamond.
;; @param carats: The weight of the rough stone.
;; @param color: The color grade.
;; @param clarity: The clarity grade.
;; @param mine-origin: The mine the diamond was extracted from.
;; @param metadata-uri: URI for additional data.
;; @returns (response uint uint) The new token ID.
(define-public (mint-rough-diamond (owner principal) (carats uint) (color (string-ascii 1)) (clarity (string-ascii 4)) (mine-origin (string-ascii 64)) (metadata-uri (string-utf8 256)))
  (let ((token-id (+ (var-get last-token-id) u1)))
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR_UNAUTHORIZED)
    (asserts! (> carats u0) ERR_INVALID_CHILD_DATA)
    (asserts! (is-valid-principal owner) ERR_INVALID_PRINCIPAL)
    (asserts! (is-valid-color color) ERR_INVALID_STRING)
    (asserts! (is-valid-clarity clarity) ERR_INVALID_STRING)
    (asserts! (is-valid-mine-origin mine-origin) ERR_INVALID_STRING)
    (asserts! (is-valid-metadata-uri metadata-uri) ERR_INVALID_STRING)
    (try! (nft-mint? diamond-twin token-id owner))
    (map-set diamond-metadata token-id {
      parent-id: none,
      is-rough: true,
      carats: carats,
      color: color,
      clarity: clarity,
      mine-origin: mine-origin,
      metadata-uri: metadata-uri
    })
    (var-set last-token-id token-id)
    (ok token-id)
  )
)

;; @desc Standard NFT transfer function.
;; @param token-id: The ID of the diamond NFT to transfer.
;; @param sender: The current owner.
;; @param recipient: The new owner.
;; @returns (response bool uint)
(define-public (transfer (token-id uint) (sender principal) (recipient principal))
  (begin
    (asserts! (is-eq tx-sender sender) ERR_UNAUTHORIZED)
    (asserts! (> token-id u0) ERR_INVALID_TOKEN_ID)
    (asserts! (is-valid-principal sender) ERR_INVALID_PRINCIPAL)
    (asserts! (is-valid-principal recipient) ERR_INVALID_PRINCIPAL)
    (asserts! (not (is-eq sender recipient)) ERR_INVALID_PRINCIPAL)
    (try! (nft-transfer? diamond-twin token-id sender recipient))
    (ok true)
  )
)

;; @desc Splits a rough diamond into multiple smaller, cut stones.
;; This is the core "meaningful" function. It burns the parent NFT and mints
;; new child NFTs, preserving the provenance link.
;; @param rough-token-id: The ID of the rough diamond NFT to split.
;; @param child-stones: A list of tuples, each defining a new cut stone.
;; @returns (response (list 10 uint) uint) A list of the new token IDs.
(define-public (split-rough-diamond
    (rough-token-id uint)
    (child-stones (list 10 {
      carats: uint,
      color: (string-ascii 1),
      clarity: (string-ascii 4),
      metadata-uri: (string-utf8 256)
    }))
  )
  (let (
    (owner-result (nft-get-owner? diamond-twin rough-token-id))
    (metadata-result (map-get? diamond-metadata rough-token-id))
    (gemologist-result (map-get? certified-gemologists contract-caller))
  )
    (asserts! (is-some owner-result) ERR_TOKEN_NOT_FOUND)
    (asserts! (is-some metadata-result) ERR_TOKEN_NOT_FOUND)
    (asserts! (is-some gemologist-result) ERR_GEMOLOGIST_NOT_FOUND)

    (let (
      (owner (unwrap-panic owner-result))
      (parent-metadata (unwrap-panic metadata-result))
      (total-child-weight (sum-carats child-stones))
    )
      ;; --- Pre-checks ---
      (asserts! (is-eq tx-sender owner) ERR_NOT_TOKEN_OWNER)
      (asserts! (unwrap-panic gemologist-result) ERR_GEMOLOGIST_NOT_FOUND)
      (asserts! (get is-rough parent-metadata) ERR_TOKEN_NOT_ROUGH)
      (asserts! (> (len child-stones) u0) ERR_INVALID_CHILD_DATA)
      (asserts! (validate-child-stones child-stones) ERR_INVALID_CHILD_DATA)
      (asserts! (<= total-child-weight (get carats parent-metadata)) ERR_WEIGHT_MISMATCH)

      ;; --- Burn the parent NFT ---
      (try! (nft-burn? diamond-twin rough-token-id owner))
      ;; Mark parent as split to prevent re-use, but keep metadata for history
      (map-set diamond-metadata rough-token-id (merge parent-metadata { is-rough: false }))

      ;; --- Mint child NFTs ---
      (ok (mint-child-stones owner rough-token-id child-stones))
    )
  )
)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Read-Only Functions
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; @desc Gets the owner of a specific diamond NFT.
;; @param token-id: The ID of the token.
;; @returns (response (optional principal) uint)
(define-read-only (get-owner (token-id uint))
  (ok (nft-get-owner? diamond-twin token-id))
)

;; @desc Gets the metadata for a specific diamond NFT.
;; @param token-id: The ID of the token.
;; @returns (response (optional {parent-id: (optional uint), is-rough: bool, carats: uint, color: (string-ascii 1), clarity: (string-ascii 4), mine-origin: (string-ascii 64), metadata-uri: (string-utf8 256)}) uint)
(define-read-only (get-diamond-metadata (token-id uint))
  (ok (map-get? diamond-metadata token-id))
)

;; @desc Gets the total number of diamonds ever minted (both active and burned).
;; @returns (response uint uint)
(define-read-only (get-last-token-id)
  (ok (var-get last-token-id))
)

;; @desc Checks if a principal is a whitelisted gemologist.
;; @param who: The principal to check.
;; @returns (response bool uint)
(define-read-only (is-gemologist (who principal))
  (ok (default-to false (map-get? certified-gemologists who)))
)

;; @desc Gets the current contract administrator.
;; @returns (response principal uint)
(define-read-only (get-contract-admin)
  (ok (var-get contract-admin))
)

;; @desc Gets the provenance chain for a diamond (parent relationships)
;; @param token-id: The ID of the token to trace
;; @returns (response (list 10 uint) uint) List of parent token IDs
(define-read-only (get-provenance-chain (token-id uint))
  (let ((metadata (map-get? diamond-metadata token-id)))
    (match metadata
      meta-data (match (get parent-id meta-data)
        parent-id (ok (list parent-id))
        (ok (list))
      )
      (err ERR_TOKEN_NOT_FOUND)
    )
  )
)

;; @desc Check if a token has been split (burned but metadata remains)
;; @param token-id: The ID of the token to check
;; @returns (response bool uint)
(define-read-only (is-token-split (token-id uint))
  (let (
    (metadata (map-get? diamond-metadata token-id))
    (owner (nft-get-owner? diamond-twin token-id))
  )
    (match metadata
      meta-data (ok (and (not (get is-rough meta-data)) (is-none owner)))
      (ok false)
    )
  )
)