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
;; Administrative Functions
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; @desc Sets the contract administrator.
;; @param new-admin: The principal of the new administrator.
;; @returns (response bool bool)
(define-public (set-contract-admin (new-admin principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR_UNAUTHORIZED)
    (ok (var-set contract-admin new-admin))
  )
)

;; @desc Adds a new gemologist to the whitelist.
;; @param gemologist: The principal of the gemologist to add.
;; @returns (response bool bool)
(define-public (add-gemologist (gemologist principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR_UNAUTHORIZED)
    (ok (map-set certified-gemologists gemologist true))
  )
)

;; @desc Removes a gemologist from the whitelist.
;; @param gemologist: The principal of the gemologist to remove.
;; @returns (response bool bool)
(define-public (remove-gemologist (gemologist principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR_UNAUTHORIZED)
    (ok (map-delete certified-gemologists gemologist))
  )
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
;; @returns (response uint) The new token ID.
(define-public (mint-rough-diamond (owner principal) (carats uint) (color (string-ascii 1)) (clarity (string-ascii 4)) (mine-origin (string-ascii 64)) (metadata-uri (string-utf8 256)))
  (let ((token-id (+ u1 (var-get last-token-id))))
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR_UNAUTHORIZED)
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
;; @returns (response bool bool)
(define-public (transfer (token-id uint) (sender principal) (recipient principal))
  (begin
    (asserts! (is-eq tx-sender sender) ERR_UNAUTHORIZED)
    (nft-transfer? diamond-twin token-id sender recipient)
  )
)

;; @desc Splits a rough diamond into multiple smaller, cut stones.
;; This is the core "meaningful" function. It burns the parent NFT and mints
;; new child NFTs, preserving the provenance link.
;; @param rough-token-id: The ID of the rough diamond NFT to split.
;; @param child-stones: A list of tuples, each defining a new cut stone.
;; @returns (response (list 10 uint)) A list of the new token IDs.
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
    (owner (unwrap! (nft-get-owner? diamond-twin rough-token-id) ERR_TOKEN_NOT_FOUND))
    (parent-metadata (unwrap! (map-get? diamond-metadata rough-token-id) ERR_TOKEN_NOT_FOUND))
    (total-child-weight (fold + (map get-carats-from-tuple child-stones) u0))
  )
    ;; --- Pre-checks ---
    (asserts! (is-eq tx-sender owner) ERR_NOT_TOKEN_OWNER)
    (asserts! (unwrap! (map-get? certified-gemologists contract-caller) ERR_GEMOLOGIST_NOT_FOUND))
    (asserts! (get is-rough parent-metadata) ERR_TOKEN_NOT_ROUGH)
    (asserts! (> (len child-stones) u0) ERR_INVALID_CHILD_DATA)
    (asserts! (<= total-child-weight (get carats parent-metadata)) ERR_WEIGHT_MISMATCH)

    ;; --- Burn the parent NFT ---
    (try! (nft-burn? diamond-twin rough-token-id owner))
    ;; Mark parent as split to prevent re-use, but keep metadata for history
    (map-set diamond-metadata rough-token-id (merge parent-metadata { is-rough: false }))

    ;; --- Mint child NFTs ---
    (ok (map (mint-child-stone owner rough-token-id) child-stones))
  ))

;; --- Private helper function for split-rough-diamond ---
(define-private (get-carats-from-tuple (stone {carats: uint}))
  (get carats stone)
)

(define-private (mint-child-stone
    (owner principal)
    (parent-id uint)
    (child-data {
      carats: uint,
      color: (string-ascii 1),
      clarity: (string-ascii 4),
      metadata-uri: (string-utf8 256)
    })
  )
  (let (
    (new-token-id (+ u1 (var-get last-token-id)))
    (parent-origin (get mine-origin (unwrap! (map-get? diamond-metadata parent-id) ERR_TOKEN_NOT_FOUND)))
  )
    (try! (nft-mint? diamond-twin new-token-id owner))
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
    new-token-id
  )
)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Read-Only Functions
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; @desc Gets the owner of a specific diamond NFT.
;; @param token-id: The ID of the token.
;; @returns (response (optional principal))
(define-read-only (get-owner (token-id uint))
  (ok (nft-get-owner? diamond-twin token-id))
)

;; @desc Gets the metadata for a specific diamond NFT.
;; @param token-id: The ID of the token.
;; @returns (response (optional (tuple)))
(define-read-only (get-diamond-metadata (token-id uint))
  (ok (map-get? diamond-metadata token-id))
)

;; @desc Gets the total number of diamonds ever minted (both active and burned).
;; @returns (response uint)
(define-read-only (get-last-token-id)
  (ok (var-get last-token-id))
)

;; @desc Checks if a principal is a whitelisted gemologist.
;; @param who: The principal to check.
;; @returns (response bool)
(define-read-only (is-gemologist (who principal))
  (ok (default-to false (map-get? certified-gemologists who)))
)

;; @desc Gets the current contract administrator.
;; @returns (response principal)
(define-read-only (get-contract-admin)
  (ok (var-get contract-admin))
)