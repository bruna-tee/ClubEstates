;; ClubEstates - Private member-only venues with access control and event hosting
;; Author: ClubEstates Protocol
;; Version: 1.0.0

;; ============================================================
;; CONSTANTS
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

(define-constant ERR-NOT-AUTHORIZED         (err u100))
(define-constant ERR-ALREADY-MEMBER         (err u101))
(define-constant ERR-NOT-MEMBER             (err u102))
(define-constant ERR-MEMBER-SUSPENDED       (err u103))
(define-constant ERR-VENUE-NOT-FOUND        (err u104))
(define-constant ERR-VENUE-INACTIVE         (err u105))
(define-constant ERR-EVENT-NOT-FOUND        (err u106))
(define-constant ERR-EVENT-FULL             (err u107))
(define-constant ERR-EVENT-NOT-OPEN         (err u108))
(define-constant ERR-ALREADY-RSVP           (err u109))
(define-constant ERR-NO-RSVP                (err u110))
(define-constant ERR-INSUFFICIENT-FUNDS     (err u111))
(define-constant ERR-INVALID-PARAM          (err u112))
(define-constant ERR-VENUE-EXISTS           (err u113))
(define-constant ERR-EVENT-PAST             (err u114))
(define-constant ERR-TRANSFER-FAILED        (err u115))
(define-constant ERR-TIER-NOT-FOUND         (err u116))
(define-constant ERR-ACCESS-DENIED          (err u117))
(define-constant ERR-REFUND-FAILED          (err u118))

;; Membership tiers
(define-constant TIER-STANDARD  u1)
(define-constant TIER-PREMIUM   u2)
(define-constant TIER-VIP       u3)

;; Member status
(define-constant STATUS-ACTIVE    u1)
(define-constant STATUS-SUSPENDED u2)
(define-constant STATUS-EXPIRED   u3)

;; Event status
(define-constant EVENT-OPEN      u1)
(define-constant EVENT-CLOSED    u2)
(define-constant EVENT-CANCELLED u3)
(define-constant EVENT-COMPLETED u4)

;; Membership durations in blocks (approx 144 blocks/day on Stacks)
(define-constant BLOCKS-PER-YEAR  u52560)
(define-constant BLOCKS-PER-MONTH u4380)

;; ============================================================
;; DATA VARS
;; ============================================================

(define-data-var next-member-id   uint u1)
(define-data-var next-venue-id    uint u1)
(define-data-var next-event-id    uint u1)
(define-data-var protocol-fee-bps uint u200)    ;; 2% default protocol fee (basis points)
(define-data-var treasury-balance uint u0)
(define-data-var total-members    uint u0)
(define-data-var total-venues     uint u0)
(define-data-var total-events     uint u0)

;; Tier pricing (in uSTX)
(define-data-var tier-standard-price uint u10000000)   ;; 10 STX/month
(define-data-var tier-premium-price  uint u25000000)   ;; 25 STX/month
(define-data-var tier-vip-price      uint u50000000)   ;; 50 STX/month

;; ============================================================
;; DATA MAPS
;; ============================================================

;; Member registry
(define-map members
  { member-id: uint }
  {
    address:        principal,
    tier:           uint,
    status:         uint,
    joined-at:      uint,
    expires-at:     uint,
    total-events:   uint,
    reputation:     uint,
    display-name:   (string-ascii 64),
    referrer:       (optional uint)
  }
)

;; Reverse lookup: address -> member-id
(define-map member-address-index
  { address: principal }
  { member-id: uint }
)

;; Venues
(define-map venues
  { venue-id: uint }
  {
    owner:          principal,
    name:           (string-ascii 64),
    description:    (string-ascii 256),
    location:       (string-ascii 128),
    capacity:       uint,
    min-tier:       uint,
    is-active:      bool,
    created-at:     uint,
    total-events:   uint,
    rating-sum:     uint,
    rating-count:   uint
  }
)

;; Venue name uniqueness index
(define-map venue-name-index
  { name: (string-ascii 64) }
  { venue-id: uint }
)

;; Events
(define-map events
  { event-id: uint }
  {
    venue-id:       uint,
    organizer:      principal,
    title:          (string-ascii 64),
    description:    (string-ascii 256),
    event-block:    uint,
    capacity:       uint,
    rsvp-count:     uint,
    ticket-price:   uint,
    min-tier:       uint,
    status:         uint,
    created-at:     uint,
    revenue:        uint
  }
)

;; RSVP tracking: event-id + member-id -> rsvp info
(define-map rsvps
  { event-id: uint, member-id: uint }
  {
    reserved-at:  uint,
    attended:     bool,
    paid:         uint
  }
)

;; Access log: tracks check-ins at venues
(define-map venue-access-log
  { venue-id: uint, member-id: uint, access-block: uint }
  {
    granted:    bool,
    reason:     (string-ascii 64)
  }
)

;; Venue ratings submitted by members
(define-map venue-ratings
  { venue-id: uint, member-id: uint }
  { rating: uint }
)

;; Referral registry
(define-map referral-rewards
  { referrer-id: uint }
  { total-referrals: uint, total-rewards: uint }
)

;; ============================================================
;; PRIVATE HELPERS
;; ============================================================

(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (get-member-id-for-address (addr principal))
  (match (map-get? member-address-index { address: addr })
    entry (some (get member-id entry))
    none
  )
)

(define-private (get-member-by-address (addr principal))
  (match (get-member-id-for-address addr)
    mid (map-get? members { member-id: mid })
    none
  )
)

(define-private (is-active-member (addr principal))
  (match (get-member-by-address addr)
    m (and
        (is-eq (get status m) STATUS-ACTIVE)
        (> (get expires-at m) stacks-block-height)
      )
    false
  )
)

(define-private (member-meets-tier (addr principal) (required-tier uint))
  (match (get-member-by-address addr)
    m (and
        (is-active-member addr)
        (>= (get tier m) required-tier)
      )
    false
  )
)

(define-private (calc-fee (amount uint) (fee-bps uint))
  (/ (* amount fee-bps) u10000)
)

(define-private (tier-price (tier uint))
  (if (is-eq tier TIER-VIP)
    (var-get tier-vip-price)
    (if (is-eq tier TIER-PREMIUM)
      (var-get tier-premium-price)
      (var-get tier-standard-price)
    )
  )
)

(define-private (is-valid-tier (tier uint))
  (or (is-eq tier TIER-STANDARD)
      (or (is-eq tier TIER-PREMIUM)
          (is-eq tier TIER-VIP)))
)

(define-private (is-valid-rating (rating uint))
  (and (>= rating u1) (<= rating u5))
)

;; ============================================================
;; READ-ONLY FUNCTIONS
;; ============================================================

(define-read-only (get-member (member-id uint))
  (map-get? members { member-id: member-id })
)

(define-read-only (get-member-by-principal (addr principal))
  (get-member-by-address addr)
)

(define-read-only (get-member-id (addr principal))
  (get-member-id-for-address addr)
)

(define-read-only (get-venue (venue-id uint))
  (map-get? venues { venue-id: venue-id })
)

(define-read-only (get-venue-by-name (name (string-ascii 64)))
  (match (map-get? venue-name-index { name: name })
    entry (map-get? venues { venue-id: (get venue-id entry) })
    none
  )
)

(define-read-only (get-event (event-id uint))
  (map-get? events { event-id: event-id })
)

(define-read-only (get-rsvp (event-id uint) (member-id uint))
  (map-get? rsvps { event-id: event-id, member-id: member-id })
)

(define-read-only (has-rsvp (event-id uint) (addr principal))
  (match (get-member-id-for-address addr)
    mid (is-some (map-get? rsvps { event-id: event-id, member-id: mid }))
    false
  )
)

(define-read-only (check-venue-access (venue-id uint) (addr principal))
  (match (map-get? venues { venue-id: venue-id })
    venue (and
            (get is-active venue)
            (member-meets-tier addr (get min-tier venue))
          )
    false
  )
)

(define-read-only (get-protocol-fee-bps)
  (var-get protocol-fee-bps)
)

(define-read-only (get-treasury-balance)
  (var-get treasury-balance)
)

(define-read-only (get-totals)
  {
    members: (var-get total-members),
    venues:  (var-get total-venues),
    events:  (var-get total-events)
  }
)

(define-read-only (get-tier-prices)
  {
    standard: (var-get tier-standard-price),
    premium:  (var-get tier-premium-price),
    vip:      (var-get tier-vip-price)
  }
)

(define-read-only (get-venue-rating (venue-id uint))
  (match (map-get? venues { venue-id: venue-id })
    venue (if (> (get rating-count venue) u0)
            (some (/ (get rating-sum venue) (get rating-count venue)))
            none
          )
    none
  )
)

(define-read-only (get-referral-stats (referrer-id uint))
  (default-to
    { total-referrals: u0, total-rewards: u0 }
    (map-get? referral-rewards { referrer-id: referrer-id })
  )
)

(define-read-only (is-member-active (addr principal))
  (is-active-member addr)
)

(define-read-only (get-membership-expiry (addr principal))
  (match (get-member-by-address addr)
    m (some (get expires-at m))
    none
  )
)

;; ============================================================
;; MEMBERSHIP MANAGEMENT
;; ============================================================

;; Join the club with a selected tier, optionally providing a referrer member-id
(define-public (join-club
    (display-name  (string-ascii 64))
    (tier          uint)
    (months        uint)
    (referrer-id   (optional uint))
  )
  (let (
    (member-id  (var-get next-member-id))
    (price      (tier-price tier))
    (duration   (* months BLOCKS-PER-MONTH))
    (total-cost (* price months))
    (fee        (calc-fee total-cost (var-get protocol-fee-bps)))
    (expires    (+ stacks-block-height duration))
  )
    ;; Validations
    (asserts! (is-valid-tier tier)                                    ERR-INVALID-PARAM)
    (asserts! (> months u0)                                           ERR-INVALID-PARAM)
    (asserts! (<= months u12)                                         ERR-INVALID-PARAM)
    (asserts! (is-none (map-get? member-address-index { address: tx-sender }))
                                                                      ERR-ALREADY-MEMBER)
    (asserts! (> (len display-name) u0)                               ERR-INVALID-PARAM)

    ;; Collect membership fee
    (asserts! (>= (stx-get-balance tx-sender) total-cost)            ERR-INSUFFICIENT-FUNDS)
    (try! (stx-transfer? total-cost tx-sender (as-contract tx-sender)))
    (var-set treasury-balance (+ (var-get treasury-balance) fee))

    ;; Handle referral reward (10% of fee goes to referrer record)
    (match referrer-id
      rid (match (map-get? members { member-id: rid })
            referrer (let (
              (reward (/ fee u10))
              (existing (default-to
                          { total-referrals: u0, total-rewards: u0 }
                          (map-get? referral-rewards { referrer-id: rid })))
            )
              (map-set referral-rewards
                { referrer-id: rid }
                {
                  total-referrals: (+ (get total-referrals existing) u1),
                  total-rewards:   (+ (get total-rewards   existing) reward)
                }
              )
            )
            true
          )
      true
    )

    ;; Register member
    (map-set members
      { member-id: member-id }
      {
        address:      tx-sender,
        tier:         tier,
        status:       STATUS-ACTIVE,
        joined-at:    stacks-block-height,
        expires-at:   expires,
        total-events: u0,
        reputation:   u100,
        display-name: display-name,
        referrer:     referrer-id
      }
    )
    (map-set member-address-index { address: tx-sender } { member-id: member-id })

    ;; Update state
    (var-set next-member-id (+ member-id u1))
    (var-set total-members  (+ (var-get total-members) u1))

    (ok member-id)
  )
)

;; Renew an existing membership
(define-public (renew-membership (tier uint) (months uint))
  (let (
    (mid    (unwrap! (get-member-id-for-address tx-sender) ERR-NOT-MEMBER))
    (member (unwrap! (map-get? members { member-id: mid }) ERR-NOT-MEMBER))
    (price  (tier-price tier))
    (total-cost (* price months))
    (fee    (calc-fee total-cost (var-get protocol-fee-bps)))
    (duration (* months BLOCKS-PER-MONTH))
    ;; If expired, start from now; otherwise extend from current expiry
    (current-expiry (get expires-at member))
    (base-block     (if (< current-expiry stacks-block-height) stacks-block-height current-expiry))
    (new-expiry     (+ base-block duration))
  )
    (asserts! (is-valid-tier tier)                    ERR-INVALID-PARAM)
    (asserts! (> months u0)                           ERR-INVALID-PARAM)
    (asserts! (<= months u12)                         ERR-INVALID-PARAM)
    (asserts! (not (is-eq (get status member) STATUS-SUSPENDED)) ERR-MEMBER-SUSPENDED)
    (asserts! (>= (stx-get-balance tx-sender) total-cost) ERR-INSUFFICIENT-FUNDS)

    (try! (stx-transfer? total-cost tx-sender (as-contract tx-sender)))
    (var-set treasury-balance (+ (var-get treasury-balance) fee))

    (map-set members
      { member-id: mid }
      (merge member {
        tier:       tier,
        status:     STATUS-ACTIVE,
        expires-at: new-expiry
      })
    )

    (ok new-expiry)
  )
)

;; Upgrade membership tier mid-cycle
(define-public (upgrade-tier (new-tier uint))
  (let (
    (mid    (unwrap! (get-member-id-for-address tx-sender) ERR-NOT-MEMBER))
    (member (unwrap! (map-get? members { member-id: mid }) ERR-NOT-MEMBER))
    (old-tier (get tier member))
    (blocks-remaining (if (> (get expires-at member) stacks-block-height)
                        (- (get expires-at member) stacks-block-height)
                        u0))
    (old-price (tier-price old-tier))
    (new-price (tier-price new-tier))
    ;; Pro-rate the upgrade cost
    (monthly-diff  (if (> new-price old-price) (- new-price old-price) u0))
    (upgrade-cost  (/ (* monthly-diff blocks-remaining) BLOCKS-PER-MONTH))
    (fee           (calc-fee upgrade-cost (var-get protocol-fee-bps)))
  )
    (asserts! (is-valid-tier new-tier)                          ERR-INVALID-PARAM)
    (asserts! (> new-tier old-tier)                             ERR-INVALID-PARAM)
    (asserts! (is-eq (get status member) STATUS-ACTIVE)         ERR-MEMBER-SUSPENDED)
    (asserts! (> (get expires-at member) stacks-block-height)   ERR-INVALID-PARAM)
    (asserts! (>= (stx-get-balance tx-sender) upgrade-cost)     ERR-INSUFFICIENT-FUNDS)

    (try! (stx-transfer? upgrade-cost tx-sender (as-contract tx-sender)))
    (var-set treasury-balance (+ (var-get treasury-balance) fee))

    (map-set members
      { member-id: mid }
      (merge member { tier: new-tier })
    )

    (ok new-tier)
  )
)

;; ============================================================
;; VENUE MANAGEMENT
;; ============================================================

;; Register a new venue (any active premium+ member can own a venue)
(define-public (register-venue
    (name        (string-ascii 64))
    (description (string-ascii 256))
    (location    (string-ascii 128))
    (capacity    uint)
    (min-tier    uint)
  )
  (let (
    (venue-id (var-get next-venue-id))
  )
    (asserts! (member-meets-tier tx-sender TIER-PREMIUM)         ERR-NOT-AUTHORIZED)
    (asserts! (> (len name) u0)                                  ERR-INVALID-PARAM)
    (asserts! (> capacity u0)                                    ERR-INVALID-PARAM)
    (asserts! (is-valid-tier min-tier)                           ERR-INVALID-PARAM)
    (asserts! (is-none (map-get? venue-name-index { name: name })) ERR-VENUE-EXISTS)

    (map-set venues
      { venue-id: venue-id }
      {
        owner:        tx-sender,
        name:         name,
        description:  description,
        location:     location,
        capacity:     capacity,
        min-tier:     min-tier,
        is-active:    true,
        created-at:   stacks-block-height,
        total-events: u0,
        rating-sum:   u0,
        rating-count: u0
      }
    )
    (map-set venue-name-index { name: name } { venue-id: venue-id })

    (var-set next-venue-id (+ venue-id u1))
    (var-set total-venues  (+ (var-get total-venues) u1))

    (ok venue-id)
  )
)

;; Update venue details (owner only)
(define-public (update-venue
    (venue-id    uint)
    (description (string-ascii 256))
    (location    (string-ascii 128))
    (capacity    uint)
    (min-tier    uint)
  )
  (let (
    (venue (unwrap! (map-get? venues { venue-id: venue-id }) ERR-VENUE-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender (get owner venue))  ERR-NOT-AUTHORIZED)
    (asserts! (> capacity u0)                      ERR-INVALID-PARAM)
    (asserts! (is-valid-tier min-tier)             ERR-INVALID-PARAM)

    (map-set venues
      { venue-id: venue-id }
      (merge venue {
        description: description,
        location:    location,
        capacity:    capacity,
        min-tier:    min-tier
      })
    )

    (ok true)
  )
)

;; Toggle venue active/inactive (owner or contract owner)
(define-public (set-venue-active (venue-id uint) (active bool))
  (let (
    (venue (unwrap! (map-get? venues { venue-id: venue-id }) ERR-VENUE-NOT-FOUND))
  )
    (asserts! (or (is-eq tx-sender (get owner venue)) (is-contract-owner)) ERR-NOT-AUTHORIZED)

    (map-set venues { venue-id: venue-id } (merge venue { is-active: active }))

    (ok true)
  )
)

;; Log venue access check-in for a member
(define-public (log-venue-access (venue-id uint))
  (let (
    (mid            (unwrap! (get-member-id-for-address tx-sender) ERR-NOT-MEMBER))
    (venue          (unwrap! (map-get? venues { venue-id: venue-id }) ERR-VENUE-NOT-FOUND))
    (access-granted (check-venue-access venue-id tx-sender))
    (reason         (if access-granted "Access granted" "Tier requirement not met"))
  )
    (asserts! (get is-active venue)        ERR-VENUE-INACTIVE)
    (asserts! (is-active-member tx-sender) ERR-NOT-MEMBER)

    (map-set venue-access-log
      { venue-id: venue-id, member-id: mid, access-block: stacks-block-height }
      { granted: access-granted, reason: reason }
    )

    (if access-granted (ok true) ERR-ACCESS-DENIED)
  )
)

;; Rate a venue (active member only, once per venue)
(define-public (rate-venue (venue-id uint) (rating uint))
  (let (
    (mid   (unwrap! (get-member-id-for-address tx-sender) ERR-NOT-MEMBER))
    (venue (unwrap! (map-get? venues { venue-id: venue-id }) ERR-VENUE-NOT-FOUND))
  )
    (asserts! (is-active-member tx-sender)                          ERR-NOT-MEMBER)
    (asserts! (is-valid-rating rating)                              ERR-INVALID-PARAM)
    (asserts! (is-none (map-get? venue-ratings { venue-id: venue-id, member-id: mid }))
                                                                    ERR-ALREADY-RSVP)

    (map-set venue-ratings { venue-id: venue-id, member-id: mid } { rating: rating })
    (map-set venues
      { venue-id: venue-id }
      (merge venue {
        rating-sum:   (+ (get rating-sum venue) rating),
        rating-count: (+ (get rating-count venue) u1)
      })
    )

    (ok true)
  )
)

;; ============================================================
;; EVENT MANAGEMENT
;; ============================================================

;; Create an event at a venue
(define-public (create-event
    (venue-id     uint)
    (title        (string-ascii 64))
    (description  (string-ascii 256))
    (event-block  uint)
    (capacity     uint)
    (ticket-price uint)
    (min-tier     uint)
  )
  (let (
    (event-id (var-get next-event-id))
    (venue    (unwrap! (map-get? venues { venue-id: venue-id }) ERR-VENUE-NOT-FOUND))
  )
    ;; Caller must be active member and either venue owner or VIP
    (asserts! (is-active-member tx-sender)              ERR-NOT-MEMBER)
    (asserts! (get is-active venue)                     ERR-VENUE-INACTIVE)
    (asserts! (or (is-eq tx-sender (get owner venue))
                  (member-meets-tier tx-sender TIER-VIP)) ERR-NOT-AUTHORIZED)
    (asserts! (> (len title) u0)                        ERR-INVALID-PARAM)
    (asserts! (> event-block stacks-block-height)       ERR-EVENT-PAST)
    (asserts! (> capacity u0)                           ERR-INVALID-PARAM)
    (asserts! (<= capacity (get capacity venue))        ERR-INVALID-PARAM)
    (asserts! (is-valid-tier min-tier)                  ERR-INVALID-PARAM)
    (asserts! (>= min-tier (get min-tier venue))        ERR-INVALID-PARAM)

    (map-set events
      { event-id: event-id }
      {
        venue-id:     venue-id,
        organizer:    tx-sender,
        title:        title,
        description:  description,
        event-block:  event-block,
        capacity:     capacity,
        rsvp-count:   u0,
        ticket-price: ticket-price,
        min-tier:     min-tier,
        status:       EVENT-OPEN,
        created-at:   stacks-block-height,
        revenue:      u0
      }
    )

    ;; Increment venue event count
    (map-set venues
      { venue-id: venue-id }
      (merge venue { total-events: (+ (get total-events venue) u1) })
    )

    (var-set next-event-id  (+ event-id u1))
    (var-set total-events   (+ (var-get total-events) u1))

    (ok event-id)
  )
)

;; RSVP to an event
(define-public (rsvp-event (event-id uint))
  (let (
    (mid    (unwrap! (get-member-id-for-address tx-sender) ERR-NOT-MEMBER))
    (member (unwrap! (map-get? members { member-id: mid }) ERR-NOT-MEMBER))
    (event  (unwrap! (map-get? events { event-id: event-id }) ERR-EVENT-NOT-FOUND))
    (price  (get ticket-price event))
    (fee    (calc-fee price (var-get protocol-fee-bps)))
  )
    (asserts! (is-active-member tx-sender)                        ERR-NOT-MEMBER)
    (asserts! (is-eq (get status event) EVENT-OPEN)               ERR-EVENT-NOT-OPEN)
    (asserts! (> (get event-block event) stacks-block-height)     ERR-EVENT-PAST)
    (asserts! (< (get rsvp-count event) (get capacity event))     ERR-EVENT-FULL)
    (asserts! (>= (get tier member) (get min-tier event))         ERR-ACCESS-DENIED)
    (asserts! (is-none (map-get? rsvps { event-id: event-id, member-id: mid }))
                                                                  ERR-ALREADY-RSVP)
    (asserts! (>= (stx-get-balance tx-sender) price)              ERR-INSUFFICIENT-FUNDS)

    ;; Collect ticket fee if non-zero
    (if (> price u0)
      (try! (stx-transfer? price tx-sender (as-contract tx-sender)))
      true
    )

    (var-set treasury-balance (+ (var-get treasury-balance) fee))

    ;; Record RSVP
    (map-set rsvps
      { event-id: event-id, member-id: mid }
      { reserved-at: stacks-block-height, attended: false, paid: price }
    )

    ;; Update event state
    (map-set events
      { event-id: event-id }
      (merge event {
        rsvp-count: (+ (get rsvp-count event) u1),
        revenue:    (+ (get revenue event) price)
      })
    )

    ;; Increment member event count
    (map-set members
      { member-id: mid }
      (merge member { total-events: (+ (get total-events member) u1) })
    )

    (ok true)
  )
)

;; Cancel an RSVP and get a refund (only if event is still open and future)
(define-public (cancel-rsvp (event-id uint))
  (let (
    (mid    (unwrap! (get-member-id-for-address tx-sender) ERR-NOT-MEMBER))
    (member (unwrap! (map-get? members { member-id: mid }) ERR-NOT-MEMBER))
    (event  (unwrap! (map-get? events { event-id: event-id }) ERR-EVENT-NOT-FOUND))
    (rsvp   (unwrap! (map-get? rsvps { event-id: event-id, member-id: mid }) ERR-NO-RSVP))
    (paid   (get paid rsvp))
    (fee    (calc-fee paid (var-get protocol-fee-bps)))
    (refund (if (> paid fee) (- paid fee) u0))
  )
    (asserts! (is-eq (get status event) EVENT-OPEN)             ERR-EVENT-NOT-OPEN)
    (asserts! (> (get event-block event) stacks-block-height)   ERR-EVENT-PAST)

    ;; Issue refund minus protocol fee
    (if (> refund u0)
      (begin
        (try! (as-contract (stx-transfer? refund tx-sender tx-sender)))
        (var-set treasury-balance (- (var-get treasury-balance) refund))
        true
      )
      true
    )

    ;; Remove RSVP
    (map-delete rsvps { event-id: event-id, member-id: mid })

    ;; Update event
    (map-set events
      { event-id: event-id }
      (merge event {
        rsvp-count: (if (> (get rsvp-count event) u0) (- (get rsvp-count event) u1) u0),
        revenue:    (if (> (get revenue event) paid)   (- (get revenue event) paid)  u0)
      })
    )

    ;; Decrement member event count
    (map-set members
      { member-id: mid }
      (merge member {
        total-events: (if (> (get total-events member) u0) (- (get total-events member) u1) u0)
      })
    )

    (ok refund)
  )
)

;; Mark attendance (organizer or venue owner checks in a member)
(define-public (mark-attended (event-id uint) (member-id uint))
  (let (
    (event  (unwrap! (map-get? events { event-id: event-id }) ERR-EVENT-NOT-FOUND))
    (rsvp   (unwrap! (map-get? rsvps { event-id: event-id, member-id: member-id }) ERR-NO-RSVP))
    (venue  (unwrap! (map-get? venues { venue-id: (get venue-id event) }) ERR-VENUE-NOT-FOUND))
    (member (unwrap! (map-get? members { member-id: member-id }) ERR-NOT-MEMBER))
  )
    (asserts! (or (is-eq tx-sender (get organizer event))
                  (is-eq tx-sender (get owner venue))
                  (is-contract-owner))                     ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status event) EVENT-OPEN)        ERR-EVENT-NOT-OPEN)

    (map-set rsvps
      { event-id: event-id, member-id: member-id }
      (merge rsvp { attended: true })
    )

    ;; Boost member reputation for attending
    (map-set members
      { member-id: member-id }
      (merge member { reputation: (+ (get reputation member) u5) })
    )

    (ok true)
  )
)

;; Close an event so no new RSVPs can be made (organizer or venue owner)
(define-public (close-event (event-id uint))
  (let (
    (event (unwrap! (map-get? events { event-id: event-id }) ERR-EVENT-NOT-FOUND))
    (venue (unwrap! (map-get? venues { venue-id: (get venue-id event) }) ERR-VENUE-NOT-FOUND))
  )
    (asserts! (or (is-eq tx-sender (get organizer event))
                  (is-eq tx-sender (get owner venue))
                  (is-contract-owner))                     ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status event) EVENT-OPEN)        ERR-EVENT-NOT-OPEN)

    (map-set events { event-id: event-id } (merge event { status: EVENT-CLOSED }))

    (ok true)
  )
)

;; Complete an event and release revenue to organizer (after event block)
(define-public (complete-event (event-id uint))
  (let (
    (event    (unwrap! (map-get? events { event-id: event-id }) ERR-EVENT-NOT-FOUND))
    (venue    (unwrap! (map-get? venues { venue-id: (get venue-id event) }) ERR-VENUE-NOT-FOUND))
    (revenue  (get revenue event))
    (fee      (calc-fee revenue (var-get protocol-fee-bps)))
    (payout   (if (> revenue fee) (- revenue fee) u0))
  )
    (asserts! (or (is-eq tx-sender (get organizer event))
                  (is-eq tx-sender (get owner venue))
                  (is-contract-owner))                           ERR-NOT-AUTHORIZED)
    (asserts! (or (is-eq (get status event) EVENT-OPEN)
                  (is-eq (get status event) EVENT-CLOSED))       ERR-EVENT-NOT-OPEN)
    (asserts! (>= stacks-block-height (get event-block event))  ERR-EVENT-NOT-OPEN)

    ;; Pay out organizer
    (if (> payout u0)
      (try! (as-contract (stx-transfer? payout tx-sender (get organizer event))))
      true
    )

    (map-set events { event-id: event-id } (merge event { status: EVENT-COMPLETED }))

    (ok payout)
  )
)

;; Cancel an event (organizer or venue owner)
(define-public (cancel-event (event-id uint))
  (let (
    (event (unwrap! (map-get? events { event-id: event-id }) ERR-EVENT-NOT-FOUND))
    (venue (unwrap! (map-get? venues { venue-id: (get venue-id event) }) ERR-VENUE-NOT-FOUND))
  )
    (asserts! (or (is-eq tx-sender (get organizer event))
                  (is-eq tx-sender (get owner venue))
                  (is-contract-owner))                     ERR-NOT-AUTHORIZED)
    (asserts! (or (is-eq (get status event) EVENT-OPEN)
                  (is-eq (get status event) EVENT-CLOSED)) ERR-EVENT-NOT-OPEN)

    (map-set events { event-id: event-id } (merge event { status: EVENT-CANCELLED }))

    (ok true)
  )
)

;; Claim refund for a cancelled event
(define-public (claim-cancelled-event-refund (event-id uint))
  (let (
    (mid   (unwrap! (get-member-id-for-address tx-sender) ERR-NOT-MEMBER))
    (event (unwrap! (map-get? events { event-id: event-id }) ERR-EVENT-NOT-FOUND))
    (rsvp  (unwrap! (map-get? rsvps { event-id: event-id, member-id: mid }) ERR-NO-RSVP))
    (paid  (get paid rsvp))
  )
    (asserts! (is-eq (get status event) EVENT-CANCELLED) ERR-EVENT-NOT-OPEN)
    (asserts! (> paid u0)                                ERR-INSUFFICIENT-FUNDS)

    ;; Full refund for cancellations
    (try! (as-contract (stx-transfer? paid tx-sender tx-sender)))

    ;; Remove RSVP so refund cannot be claimed twice
    (map-delete rsvps { event-id: event-id, member-id: mid })

    (ok paid)
  )
)

;; ============================================================
;; ADMIN FUNCTIONS
;; ============================================================

;; Suspend a member (contract owner only)
(define-public (suspend-member (member-id uint))
  (let (
    (member (unwrap! (map-get? members { member-id: member-id }) ERR-NOT-MEMBER))
  )
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)

    (map-set members
      { member-id: member-id }
      (merge member { status: STATUS-SUSPENDED })
    )

    (ok true)
  )
)

;; Reinstate a suspended member (contract owner only)
(define-public (reinstate-member (member-id uint))
  (let (
    (member (unwrap! (map-get? members { member-id: member-id }) ERR-NOT-MEMBER))
  )
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)

    (map-set members
      { member-id: member-id }
      (merge member { status: STATUS-ACTIVE })
    )

    (ok true)
  )
)

;; Update protocol fee - max 10% (contract owner only)
(define-public (set-protocol-fee (new-fee-bps uint))
  (begin
    (asserts! (is-contract-owner)    ERR-NOT-AUTHORIZED)
    (asserts! (<= new-fee-bps u1000) ERR-INVALID-PARAM)

    (var-set protocol-fee-bps new-fee-bps)

    (ok true)
  )
)

;; Update tier pricing (contract owner only)
(define-public (set-tier-price (tier uint) (new-price uint))
  (begin
    (asserts! (is-contract-owner)  ERR-NOT-AUTHORIZED)
    (asserts! (is-valid-tier tier) ERR-INVALID-PARAM)
    (asserts! (> new-price u0)     ERR-INVALID-PARAM)

    (if (is-eq tier TIER-VIP)
      (var-set tier-vip-price new-price)
      (if (is-eq tier TIER-PREMIUM)
        (var-set tier-premium-price new-price)
        (var-set tier-standard-price new-price)
      )
    )

    (ok true)
  )
)

;; Withdraw accumulated treasury to contract owner
(define-public (withdraw-treasury (amount uint))
  (begin
    (asserts! (is-contract-owner)                    ERR-NOT-AUTHORIZED)
    (asserts! (<= amount (var-get treasury-balance)) ERR-INSUFFICIENT-FUNDS)
    (asserts! (> amount u0)                          ERR-INVALID-PARAM)

    (try! (as-contract (stx-transfer? amount tx-sender CONTRACT-OWNER)))
    (var-set treasury-balance (- (var-get treasury-balance) amount))

    (ok amount)
  )
)
