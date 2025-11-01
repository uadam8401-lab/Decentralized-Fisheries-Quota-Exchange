;; Quota Token Contract
;; ERC-1155 style quota tokens with seasonal issuance and burn-on-landing

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-insufficient-balance (err u102))
(define-constant err-invalid-species (err u103))
(define-constant err-season-not-active (err u104))
(define-constant err-already-licensed (err u105))
(define-constant err-not-licensed (err u106))
(define-constant err-invalid-amount (err u107))
(define-constant err-quota-expired (err u108))
(define-constant err-transfer-failed (err u109))

;; Data Variables
(define-data-var current-season uint u0)
(define-data-var season-active bool false)
(define-data-var next-species-id uint u1)

;; Data Maps
;; Track quota balances: (owner, species-id) -> amount
(define-map quota-balances
  { owner: principal, species-id: uint }
  { balance: uint }
)

;; Track species information
(define-map species-info
  { species-id: uint }
  {
    name: (string-ascii 50),
    season-quota: uint,
    total-issued: uint,
    active: bool
  }
)

;; Track licensed operators
(define-map licensed-operators
  { operator: principal }
  {
    licensed: bool,
    license-expiry: uint,
    vessel-id: (string-ascii 50)
  }
)

;; Track season quotas per operator
(define-map season-operator-quotas
  { operator: principal, species-id: uint, season: uint }
  { allocated: uint, burned: uint }
)

;; Track total burned tokens per species per season
(define-map season-species-totals
  { species-id: uint, season: uint }
  { total-burned: uint, total-allocated: uint }
)

;; Read-only functions
(define-read-only (get-balance (owner principal) (species-id uint))
  (default-to { balance: u0 }
    (map-get? quota-balances { owner: owner, species-id: species-id })
  )
)

(define-read-only (get-species-info (species-id uint))
  (map-get? species-info { species-id: species-id })
)

(define-read-only (get-current-season)
  (var-get current-season)
)

(define-read-only (is-season-active)
  (var-get season-active)
)

(define-read-only (is-licensed (operator principal))
  (match (map-get? licensed-operators { operator: operator })
    license-data (and (get licensed license-data) (> (get license-expiry license-data) stacks-block-height))
    false
  )
)

(define-read-only (get-operator-license (operator principal))
  (map-get? licensed-operators { operator: operator })
)

(define-read-only (get-season-quota (operator principal) (species-id uint) (season uint))
  (default-to { allocated: u0, burned: u0 }
    (map-get? season-operator-quotas { operator: operator, species-id: species-id, season: season })
  )
)

;; Private functions
(define-private (set-balance (owner principal) (species-id uint) (amount uint))
  (map-set quota-balances
    { owner: owner, species-id: species-id }
    { balance: amount }
  )
)

;; Public functions

;; Register a new species for quota management
(define-public (register-species (name (string-ascii 50)) (season-quota uint))
  (let
    (
      (species-id (var-get next-species-id))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> season-quota u0) err-invalid-amount)
    (map-set species-info
      { species-id: species-id }
      {
        name: name,
        season-quota: season-quota,
        total-issued: u0,
        active: true
      }
    )
    (var-set next-species-id (+ species-id u1))
    (ok species-id)
  )
)

;; License a fishing operator
(define-public (license-operator (operator principal) (vessel-id (string-ascii 50)) (expiry-blocks uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none (map-get? licensed-operators { operator: operator })) err-already-licensed)
    (map-set licensed-operators
      { operator: operator }
      {
        licensed: true,
        license-expiry: (+ stacks-block-height expiry-blocks),
        vessel-id: vessel-id
      }
    )
    (ok true)
  )
)

;; Renew operator license
(define-public (renew-license (operator principal) (additional-blocks uint))
  (let
    (
      (current-license (unwrap! (map-get? licensed-operators { operator: operator }) err-not-licensed))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set licensed-operators
      { operator: operator }
      (merge current-license { license-expiry: (+ (get license-expiry current-license) additional-blocks) })
    )
    (ok true)
  )
)

;; Start a new fishing season
(define-public (start-season)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (not (var-get season-active)) err-season-not-active)
    (var-set current-season (+ (var-get current-season) u1))
    (var-set season-active true)
    (ok (var-get current-season))
  )
)

;; End the current fishing season
(define-public (end-season)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (var-get season-active) err-season-not-active)
    (var-set season-active false)
    (ok true)
  )
)

;; Issue quota tokens to a licensed operator
(define-public (issue-quota (operator principal) (species-id uint) (amount uint))
  (let
    (
      (current-balance (get balance (get-balance operator species-id)))
      (species (unwrap! (map-get? species-info { species-id: species-id }) err-invalid-species))
      (current-season-num (var-get current-season))
      (season-quota (default-to { allocated: u0, burned: u0 }
        (map-get? season-operator-quotas { operator: operator, species-id: species-id, season: current-season-num })
      ))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (var-get season-active) err-season-not-active)
    (asserts! (is-licensed operator) err-not-licensed)
    (asserts! (get active species) err-invalid-species)
    (asserts! (> amount u0) err-invalid-amount)
    
    ;; Update balance
    (set-balance operator species-id (+ current-balance amount))
    
    ;; Update season quota tracking
    (map-set season-operator-quotas
      { operator: operator, species-id: species-id, season: current-season-num }
      { allocated: (+ (get allocated season-quota) amount), burned: (get burned season-quota) }
    )
    
    ;; Update species total issued
    (map-set species-info
      { species-id: species-id }
      (merge species { total-issued: (+ (get total-issued species) amount) })
    )
    
    (ok true)
  )
)

;; Transfer quota tokens between operators
(define-public (transfer (recipient principal) (species-id uint) (amount uint))
  (let
    (
      (sender-balance (get balance (get-balance tx-sender species-id)))
      (recipient-balance (get balance (get-balance recipient species-id)))
    )
    (asserts! (var-get season-active) err-season-not-active)
    (asserts! (is-licensed tx-sender) err-not-licensed)
    (asserts! (is-licensed recipient) err-not-licensed)
    (asserts! (>= sender-balance amount) err-insufficient-balance)
    (asserts! (> amount u0) err-invalid-amount)
    
    ;; Update balances
    (set-balance tx-sender species-id (- sender-balance amount))
    (set-balance recipient species-id (+ recipient-balance amount))
    
    (ok true)
  )
)

;; Burn quota tokens when catch is landed
(define-public (burn-on-landing (operator principal) (species-id uint) (amount uint))
  (let
    (
      (current-balance (get balance (get-balance operator species-id)))
      (current-season-num (var-get current-season))
      (season-quota (unwrap! (map-get? season-operator-quotas 
        { operator: operator, species-id: species-id, season: current-season-num })
        err-not-authorized
      ))
      (season-totals (default-to { total-burned: u0, total-allocated: u0 }
        (map-get? season-species-totals { species-id: species-id, season: current-season-num })
      ))
    )
    (asserts! (or (is-eq tx-sender contract-owner) (is-eq tx-sender operator)) err-not-authorized)
    (asserts! (>= current-balance amount) err-insufficient-balance)
    (asserts! (> amount u0) err-invalid-amount)
    
    ;; Burn tokens by reducing balance
    (set-balance operator species-id (- current-balance amount))
    
    ;; Update season tracking
    (map-set season-operator-quotas
      { operator: operator, species-id: species-id, season: current-season-num }
      { allocated: (get allocated season-quota), burned: (+ (get burned season-quota) amount) }
    )
    
    ;; Update season totals
    (map-set season-species-totals
      { species-id: species-id, season: current-season-num }
      { total-burned: (+ (get total-burned season-totals) amount), 
        total-allocated: (get total-allocated season-totals) }
    )
    
    (ok true)
  )
)

;; Revoke operator license
(define-public (revoke-license (operator principal))
  (let
    (
      (current-license (unwrap! (map-get? licensed-operators { operator: operator }) err-not-licensed))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set licensed-operators
      { operator: operator }
      (merge current-license { licensed: false })
    )
    (ok true)
  )
)

;; Update species quota limit
(define-public (update-species-quota (species-id uint) (new-quota uint))
  (let
    (
      (species (unwrap! (map-get? species-info { species-id: species-id }) err-invalid-species))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> new-quota u0) err-invalid-amount)
    (map-set species-info
      { species-id: species-id }
      (merge species { season-quota: new-quota })
    )
    (ok true)
  )
)

;; Deactivate a species
(define-public (deactivate-species (species-id uint))
  (let
    (
      (species (unwrap! (map-get? species-info { species-id: species-id }) err-invalid-species))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set species-info
      { species-id: species-id }
      (merge species { active: false })
    )
    (ok true)
  )
)

;; title: quota-token
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

