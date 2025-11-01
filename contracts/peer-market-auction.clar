;; Peer Market Auction Contract
;; Dutch and sealed-bid auctions for quota reallocation

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u300))
(define-constant err-not-authorized (err u301))
(define-constant err-auction-not-found (err u302))
(define-constant err-auction-ended (err u303))
(define-constant err-auction-active (err u304))
(define-constant err-insufficient-quota (err u305))
(define-constant err-invalid-bid (err u306))
(define-constant err-bid-too-low (err u307))
(define-constant err-auction-not-ended (err u308))
(define-constant err-already-claimed (err u309))
(define-constant err-invalid-auction-type (err u310))
(define-constant err-no-bids (err u311))
(define-constant err-not-winner (err u312))

;; Data Variables
(define-data-var next-auction-id uint u1)
(define-data-var next-bid-id uint u1)

;; Auction types
(define-constant auction-type-dutch "dutch")
(define-constant auction-type-sealed "sealed")
(define-constant auction-type-direct "direct")

;; Data Maps

;; Auctions
(define-map auctions
  { auction-id: uint }
  {
    seller: principal,
    species-id: uint,
    amount: uint,
    auction-type: (string-ascii 20),
    start-price: uint,
    reserve-price: uint,
    start-block: uint,
    end-block: uint,
    price-decay-rate: uint,
    active: bool,
    settled: bool,
    winner: (optional principal),
    final-price: uint
  }
)

;; Bids for sealed auctions
(define-map sealed-bids
  { bid-id: uint }
  {
    auction-id: uint,
    bidder: principal,
    bid-amount: uint,
    bid-price: uint,
    timestamp: uint,
    revealed: bool
  }
)

;; Track highest bid per auction
(define-map auction-highest-bids
  { auction-id: uint }
  { bid-id: uint, bidder: principal, amount: uint, price: uint }
)

;; Track user bids per auction
(define-map user-auction-bids
  { auction-id: uint, bidder: principal }
  { bid-count: uint, total-amount: uint }
)

;; Direct offers
(define-map direct-offers
  { offer-id: uint }
  {
    seller: principal,
    buyer: principal,
    species-id: uint,
    amount: uint,
    price: uint,
    expiry: uint,
    accepted: bool,
    cancelled: bool
  }
)

;; Auction statistics
(define-map auction-stats
  { auction-id: uint }
  { total-bids: uint, unique-bidders: uint, total-volume: uint }
)

;; Read-only functions

(define-read-only (get-auction (auction-id uint))
  (map-get? auctions { auction-id: auction-id })
)

(define-read-only (get-sealed-bid (bid-id uint))
  (map-get? sealed-bids { bid-id: bid-id })
)

(define-read-only (get-highest-bid (auction-id uint))
  (map-get? auction-highest-bids { auction-id: auction-id })
)

(define-read-only (get-direct-offer (offer-id uint))
  (map-get? direct-offers { offer-id: offer-id })
)

(define-read-only (get-user-bids (auction-id uint) (bidder principal))
  (default-to { bid-count: u0, total-amount: u0 }
    (map-get? user-auction-bids { auction-id: auction-id, bidder: bidder })
  )
)

(define-read-only (get-auction-stats (auction-id uint))
  (default-to { total-bids: u0, unique-bidders: u0, total-volume: u0 }
    (map-get? auction-stats { auction-id: auction-id })
  )
)

;; Calculate current Dutch auction price
(define-read-only (calculate-dutch-price (auction-id uint))
  (match (map-get? auctions { auction-id: auction-id })
    auction
      (let
        (
          (blocks-elapsed (- stacks-block-height (get start-block auction)))
          (price-reduction (* blocks-elapsed (get price-decay-rate auction)))
          (current-price (if (> (get start-price auction) price-reduction)
            (- (get start-price auction) price-reduction)
            (get reserve-price auction)
          ))
        )
        (if (< current-price (get reserve-price auction))
          (ok (get reserve-price auction))
          (ok current-price)
        )
      )
    (err err-auction-not-found)
  )
)

(define-read-only (is-auction-active (auction-id uint))
  (match (map-get? auctions { auction-id: auction-id })
    auction (and
      (get active auction)
      (>= stacks-block-height (get start-block auction))
      (< stacks-block-height (get end-block auction))
      (not (get settled auction))
    )
    false
  )
)

;; Private helper functions

(define-private (update-auction-stats (auction-id uint) (bid-amount uint) (is-new-bidder bool))
  (let
    (
      (current-stats (get-auction-stats auction-id))
    )
    (map-set auction-stats
      { auction-id: auction-id }
      {
        total-bids: (+ (get total-bids current-stats) u1),
        unique-bidders: (if is-new-bidder
          (+ (get unique-bidders current-stats) u1)
          (get unique-bidders current-stats)
        ),
        total-volume: (+ (get total-volume current-stats) bid-amount)
      }
    )
    true
  )
)

;; Public functions

;; Create a Dutch auction
(define-public (create-dutch-auction (species-id uint) (amount uint) (start-price uint) (reserve-price uint) (duration uint) (decay-rate uint))
  (let
    (
      (auction-id (var-get next-auction-id))
    )
    (asserts! (> amount u0) err-insufficient-quota)
    (asserts! (> start-price reserve-price) err-invalid-bid)
    (asserts! (> duration u0) err-invalid-auction-type)
    (asserts! (> decay-rate u0) err-invalid-auction-type)
    
    (map-set auctions
      { auction-id: auction-id }
      {
        seller: tx-sender,
        species-id: species-id,
        amount: amount,
        auction-type: auction-type-dutch,
        start-price: start-price,
        reserve-price: reserve-price,
        start-block: stacks-block-height,
        end-block: (+ stacks-block-height duration),
        price-decay-rate: decay-rate,
        active: true,
        settled: false,
        winner: none,
        final-price: u0
      }
    )
    
    (var-set next-auction-id (+ auction-id u1))
    (ok auction-id)
  )
)

;; Create a sealed-bid auction
(define-public (create-sealed-auction (species-id uint) (amount uint) (reserve-price uint) (duration uint))
  (let
    (
      (auction-id (var-get next-auction-id))
    )
    (asserts! (> amount u0) err-insufficient-quota)
    (asserts! (> duration u0) err-invalid-auction-type)
    
    (map-set auctions
      { auction-id: auction-id }
      {
        seller: tx-sender,
        species-id: species-id,
        amount: amount,
        auction-type: auction-type-sealed,
        start-price: u0,
        reserve-price: reserve-price,
        start-block: stacks-block-height,
        end-block: (+ stacks-block-height duration),
        price-decay-rate: u0,
        active: true,
        settled: false,
        winner: none,
        final-price: u0
      }
    )
    
    (var-set next-auction-id (+ auction-id u1))
    (ok auction-id)
  )
)

;; Buy from Dutch auction at current price
(define-public (buy-dutch (auction-id uint))
  (let
    (
      (auction (unwrap! (map-get? auctions { auction-id: auction-id }) err-auction-not-found))
      (current-price (unwrap! (calculate-dutch-price auction-id) err-auction-not-found))
    )
    (asserts! (is-auction-active auction-id) err-auction-ended)
    (asserts! (is-eq (get auction-type auction) auction-type-dutch) err-invalid-auction-type)
    (asserts! (not (is-eq tx-sender (get seller auction))) err-not-authorized)
    
    ;; Mark auction as settled
    (map-set auctions
      { auction-id: auction-id }
      (merge auction {
        active: false,
        settled: true,
        winner: (some tx-sender),
        final-price: current-price
      })
    )
    
    (ok { price: current-price, amount: (get amount auction) })
  )
)

;; Submit sealed bid
(define-public (submit-sealed-bid (auction-id uint) (bid-amount uint) (bid-price uint))
  (let
    (
      (auction (unwrap! (map-get? auctions { auction-id: auction-id }) err-auction-not-found))
      (bid-id (var-get next-bid-id))
      (user-bids (get-user-bids auction-id tx-sender))
      (is-new-bidder (is-eq (get bid-count user-bids) u0))
    )
    (asserts! (is-auction-active auction-id) err-auction-ended)
    (asserts! (is-eq (get auction-type auction) auction-type-sealed) err-invalid-auction-type)
    (asserts! (not (is-eq tx-sender (get seller auction))) err-not-authorized)
    (asserts! (> bid-amount u0) err-invalid-bid)
    (asserts! (>= bid-price (get reserve-price auction)) err-bid-too-low)
    (asserts! (<= bid-amount (get amount auction)) err-invalid-bid)
    
    ;; Store sealed bid
    (map-set sealed-bids
      { bid-id: bid-id }
      {
        auction-id: auction-id,
        bidder: tx-sender,
        bid-amount: bid-amount,
        bid-price: bid-price,
        timestamp: stacks-block-height,
        revealed: false
      }
    )
    
    ;; Update user bid tracking
    (map-set user-auction-bids
      { auction-id: auction-id, bidder: tx-sender }
      {
        bid-count: (+ (get bid-count user-bids) u1),
        total-amount: (+ (get total-amount user-bids) bid-amount)
      }
    )
    
    ;; Update stats
    (update-auction-stats auction-id bid-amount is-new-bidder)
    
    ;; Check if this is the highest bid so far
    (match (map-get? auction-highest-bids { auction-id: auction-id })
      highest-bid
        (if (> bid-price (get price highest-bid))
          (map-set auction-highest-bids
            { auction-id: auction-id }
            { bid-id: bid-id, bidder: tx-sender, amount: bid-amount, price: bid-price }
          )
          true
        )
      (map-set auction-highest-bids
        { auction-id: auction-id }
        { bid-id: bid-id, bidder: tx-sender, amount: bid-amount, price: bid-price }
      )
    )
    
    (var-set next-bid-id (+ bid-id u1))
    (ok bid-id)
  )
)

;; Settle sealed-bid auction (can only be called after auction ends)
(define-public (settle-sealed-auction (auction-id uint))
  (let
    (
      (auction (unwrap! (map-get? auctions { auction-id: auction-id }) err-auction-not-found))
      (highest-bid (unwrap! (map-get? auction-highest-bids { auction-id: auction-id }) err-no-bids))
    )
    (asserts! (is-eq (get auction-type auction) auction-type-sealed) err-invalid-auction-type)
    (asserts! (>= stacks-block-height (get end-block auction)) err-auction-active)
    (asserts! (not (get settled auction)) err-already-claimed)
    (asserts! (>= (get price highest-bid) (get reserve-price auction)) err-bid-too-low)
    
    ;; Mark auction as settled
    (map-set auctions
      { auction-id: auction-id }
      (merge auction {
        active: false,
        settled: true,
        winner: (some (get bidder highest-bid)),
        final-price: (get price highest-bid)
      })
    )
    
    (ok {
      winner: (get bidder highest-bid),
      amount: (get amount highest-bid),
      price: (get price highest-bid)
    })
  )
)

;; Create direct offer
(define-public (create-direct-offer (buyer principal) (species-id uint) (amount uint) (price uint) (duration uint))
  (let
    (
      (offer-id (var-get next-auction-id))
    )
    (asserts! (> amount u0) err-insufficient-quota)
    (asserts! (> price u0) err-invalid-bid)
    (asserts! (not (is-eq tx-sender buyer)) err-not-authorized)
    
    (map-set direct-offers
      { offer-id: offer-id }
      {
        seller: tx-sender,
        buyer: buyer,
        species-id: species-id,
        amount: amount,
        price: price,
        expiry: (+ stacks-block-height duration),
        accepted: false,
        cancelled: false
      }
    )
    
    (var-set next-auction-id (+ offer-id u1))
    (ok offer-id)
  )
)

;; Accept direct offer
(define-public (accept-direct-offer (offer-id uint))
  (let
    (
      (offer (unwrap! (map-get? direct-offers { offer-id: offer-id }) err-auction-not-found))
    )
    (asserts! (is-eq tx-sender (get buyer offer)) err-not-authorized)
    (asserts! (< stacks-block-height (get expiry offer)) err-auction-ended)
    (asserts! (not (get accepted offer)) err-already-claimed)
    (asserts! (not (get cancelled offer)) err-auction-ended)
    
    (map-set direct-offers
      { offer-id: offer-id }
      (merge offer { accepted: true })
    )
    
    (ok true)
  )
)

;; Cancel auction (only if no bids or by owner before start)
(define-public (cancel-auction (auction-id uint))
  (let
    (
      (auction (unwrap! (map-get? auctions { auction-id: auction-id }) err-auction-not-found))
      (stats (get-auction-stats auction-id))
    )
    (asserts! (is-eq tx-sender (get seller auction)) err-not-authorized)
    (asserts! (not (get settled auction)) err-already-claimed)
    (asserts! (is-eq (get total-bids stats) u0) err-auction-active)
    
    (map-set auctions
      { auction-id: auction-id }
      (merge auction { active: false, settled: true })
    )
    
    (ok true)
  )
)

;; Cancel direct offer
(define-public (cancel-direct-offer (offer-id uint))
  (let
    (
      (offer (unwrap! (map-get? direct-offers { offer-id: offer-id }) err-auction-not-found))
    )
    (asserts! (is-eq tx-sender (get seller offer)) err-not-authorized)
    (asserts! (not (get accepted offer)) err-already-claimed)
    (asserts! (not (get cancelled offer)) err-already-claimed)
    
    (map-set direct-offers
      { offer-id: offer-id }
      (merge offer { cancelled: true })
    )
    
    (ok true)
  )
)

;; Extend auction duration (only by seller, before end)
(define-public (extend-auction (auction-id uint) (additional-blocks uint))
  (let
    (
      (auction (unwrap! (map-get? auctions { auction-id: auction-id }) err-auction-not-found))
    )
    (asserts! (is-eq tx-sender (get seller auction)) err-not-authorized)
    (asserts! (get active auction) err-auction-ended)
    (asserts! (< stacks-block-height (get end-block auction)) err-auction-ended)
    (asserts! (> additional-blocks u0) err-invalid-bid)
    
    (map-set auctions
      { auction-id: auction-id }
      (merge auction { end-block: (+ (get end-block auction) additional-blocks) })
    )
    
    (ok true)
  )
)

;; title: peer-market-auction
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

