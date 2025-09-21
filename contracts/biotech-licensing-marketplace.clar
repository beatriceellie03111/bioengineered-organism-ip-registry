;; Biotech Licensing Marketplace Contract
;; Facilitates licensing agreements for genetic sequences and biological designs,
;; manages royalty payments for biotech IP usage, and provides collaboration tools

;; Error constants
(define-constant ERR-NOT-AUTHORIZED (err u401))
(define-constant ERR-LICENSE-NOT-FOUND (err u404))
(define-constant ERR-INVALID-TERMS (err u400))
(define-constant ERR-INSUFFICIENT-FUNDS (err u402))
(define-constant ERR-LICENSE-EXPIRED (err u403))
(define-constant ERR-ALREADY-LICENSED (err u405))

;; Contract owner
(define-constant CONTRACT-OWNER tx-sender)

;; Data structures
(define-map licensing-agreements
  { license-id: (buff 32) }
  {
    sequence-id: (buff 32),
    licensor: principal,
    licensee: principal,
    license-type: (string-ascii 32), ;; "exclusive", "non-exclusive", "research-only"
    royalty-rate: uint, ;; Basis points (10000 = 100%)
    upfront-payment: uint,
    minimum-royalty: uint,
    license-duration: uint,
    start-block: uint,
    end-block: uint,
    usage-restrictions: (string-ascii 256),
    field-of-use: (string-ascii 256),
    territory: (string-ascii 64)
  }
)

(define-map royalty-payments
  { payment-id: (buff 32) }
  {
    license-id: (buff 32),
    payer: principal,
    recipient: principal,
    amount: uint,
    payment-period: (string-ascii 16),
    revenue-reported: uint,
    payment-date: uint,
    verification-status: (string-ascii 16)
  }
)

(define-map license-marketplace
  { offer-id: (buff 32) }
  {
    sequence-id: (buff 32),
    licensor: principal,
    asking-price: uint,
    royalty-rate: uint,
    license-type: (string-ascii 32),
    minimum-term: uint,
    maximum-term: uint,
    field-restrictions: (string-ascii 256),
    offer-status: (string-ascii 16), ;; "active", "sold", "expired"
    created-at: uint,
    expires-at: uint
  }
)

(define-map collaboration-proposals
  { proposal-id: (buff 32) }
  {
    proposer: principal,
    target-sequences: (list 5 (buff 32)),
    collaboration-type: (string-ascii 32), ;; "joint-development", "research", "commercialization"
    proposed-terms: (string-ascii 512),
    funding-commitment: uint,
    duration-blocks: uint,
    ip-sharing-model: (string-ascii 128),
    status: (string-ascii 16), ;; "pending", "accepted", "rejected"
    created-at: uint,
    responses: (list 10 { responder: principal, response: (string-ascii 16), timestamp: uint })
  }
)

(define-map revenue-sharing-pools
  { pool-id: (buff 32) }
  {
    sequence-id: (buff 32),
    pool-creator: principal,
    total-shares: uint,
    accumulated-revenue: uint,
    distribution-frequency: uint, ;; blocks between distributions
    last-distribution: uint,
    pool-status: (string-ascii 16),
    participants: (list 20 { participant: principal, shares: uint, joined-at: uint })
  }
)

;; Marketplace state
(define-data-var next-license-id uint u1)
(define-data-var platform-fee-rate uint u250) ;; 2.5% platform fee
(define-data-var total-licenses uint u0)
(define-data-var total-royalty-volume uint u0)
(define-data-var marketplace-paused bool false)

;; Helper functions
(define-private (generate-license-id (licensor principal) (sequence-id (buff 32)))
  (keccak256 0x1111222233334444555566667777888899990000aaaabbbbccccddddeeeeff00)
)

(define-private (generate-payment-id (license-id (buff 32)) (payment-date uint))
  (keccak256 0xaaabbbbccccddddeeeeffffaaaabbbbccccddddeeeeffffaaaabbbbccccdddd0)
)

(define-private (calculate-platform-fee (amount uint))
  (/ (* amount (var-get platform-fee-rate)) u10000)
)

(define-private (validate-license-terms 
  (royalty-rate uint) 
  (license-duration uint)
  (upfront-payment uint))
  (and
    (<= royalty-rate u5000) ;; Max 50% royalty
    (> license-duration u0)
    (>= upfront-payment u0)
  )
)

;; Public functions
(define-public (create-licensing-offer
  (sequence-id (buff 32))
  (asking-price uint)
  (royalty-rate uint)
  (license-type (string-ascii 32))
  (minimum-term uint)
  (field-restrictions (string-ascii 256))
  (offer-duration uint))
  (let 
    ((offer-id (keccak256 0x1122334455667788990011223344556677889900112233445566778899001122))
     (current-block burn-block-height))
    (asserts! (validate-license-terms royalty-rate minimum-term asking-price) ERR-INVALID-TERMS)
    (asserts! (not (var-get marketplace-paused)) ERR-NOT-AUTHORIZED)
    (map-set license-marketplace
      { offer-id: offer-id }
      {
        sequence-id: sequence-id,
        licensor: tx-sender,
        asking-price: asking-price,
        royalty-rate: royalty-rate,
        license-type: license-type,
        minimum-term: minimum-term,
        maximum-term: (+ minimum-term u52560), ;; +1 year default max
        field-restrictions: field-restrictions,
        offer-status: "active",
        created-at: current-block,
        expires-at: (+ current-block offer-duration)
      })
    (ok { offer-id: offer-id, expires-at: (+ current-block offer-duration) })))

(define-public (accept-licensing-offer
  (offer-id (buff 32))
  (proposed-duration uint)
  (usage-restrictions (string-ascii 256)))
  (let 
    ((offer (unwrap! (map-get? license-marketplace { offer-id: offer-id }) ERR-LICENSE-NOT-FOUND))
     (license-id (generate-license-id (get licensor offer) (get sequence-id offer)))
     (current-block burn-block-height)
     (platform-fee (calculate-platform-fee (get asking-price offer))))
    (asserts! (is-eq (get offer-status offer) "active") ERR-LICENSE-EXPIRED)
    (asserts! (< current-block (get expires-at offer)) ERR-LICENSE-EXPIRED)
    (asserts! (>= proposed-duration (get minimum-term offer)) ERR-INVALID-TERMS)
    (asserts! (<= proposed-duration (get maximum-term offer)) ERR-INVALID-TERMS)
    ;; Process upfront payment
    (try! (stx-transfer? (get asking-price offer) tx-sender (get licensor offer)))
    (try! (stx-transfer? platform-fee tx-sender CONTRACT-OWNER))
    ;; Create license agreement
    (map-set licensing-agreements
      { license-id: license-id }
      {
        sequence-id: (get sequence-id offer),
        licensor: (get licensor offer),
        licensee: tx-sender,
        license-type: (get license-type offer),
        royalty-rate: (get royalty-rate offer),
        upfront-payment: (get asking-price offer),
        minimum-royalty: u0,
        license-duration: proposed-duration,
        start-block: current-block,
        end-block: (+ current-block proposed-duration),
        usage-restrictions: usage-restrictions,
        field-of-use: (get field-restrictions offer),
        territory: "worldwide"
      })
    ;; Mark offer as sold
    (map-set license-marketplace
      { offer-id: offer-id }
      (merge offer { offer-status: "sold" }))
    (var-set total-licenses (+ (var-get total-licenses) u1))
    (ok { license-id: license-id, duration: proposed-duration })))

(define-public (pay-royalties
  (license-id (buff 32))
  (revenue-amount uint)
  (payment-period (string-ascii 16)))
  (let 
    ((license (unwrap! (map-get? licensing-agreements { license-id: license-id }) ERR-LICENSE-NOT-FOUND))
     (royalty-amount (/ (* revenue-amount (get royalty-rate license)) u10000))
     (payment-id (generate-payment-id license-id burn-block-height))
     (platform-fee (calculate-platform-fee royalty-amount)))
    (asserts! (is-eq tx-sender (get licensee license)) ERR-NOT-AUTHORIZED)
    (asserts! (< burn-block-height (get end-block license)) ERR-LICENSE-EXPIRED)
    (asserts! (> royalty-amount u0) ERR-INSUFFICIENT-FUNDS)
    ;; Transfer royalty payment
    (try! (stx-transfer? royalty-amount tx-sender (get licensor license)))
    (try! (stx-transfer? platform-fee tx-sender CONTRACT-OWNER))
    ;; Record payment
    (map-set royalty-payments
      { payment-id: payment-id }
      {
        license-id: license-id,
        payer: tx-sender,
        recipient: (get licensor license),
        amount: royalty-amount,
        payment-period: payment-period,
        revenue-reported: revenue-amount,
        payment-date: burn-block-height,
        verification-status: "pending"
      })
    (var-set total-royalty-volume (+ (var-get total-royalty-volume) royalty-amount))
    (ok { payment-id: payment-id, royalty-paid: royalty-amount })))

(define-public (create-collaboration-proposal
  (target-sequences (list 5 (buff 32)))
  (collaboration-type (string-ascii 32))
  (proposed-terms (string-ascii 512))
  (funding-commitment uint)
  (duration-blocks uint)
  (ip-sharing-model (string-ascii 128)))
  (let 
    ((proposal-id (keccak256 0xfedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210)))
    (asserts! (> (len target-sequences) u0) ERR-INVALID-TERMS)
    (asserts! (> duration-blocks u0) ERR-INVALID-TERMS)
    (if (> funding-commitment u0)
      (try! (stx-transfer? funding-commitment tx-sender (as-contract tx-sender)))
      true)
    (map-set collaboration-proposals
      { proposal-id: proposal-id }
      {
        proposer: tx-sender,
        target-sequences: target-sequences,
        collaboration-type: collaboration-type,
        proposed-terms: proposed-terms,
        funding-commitment: funding-commitment,
        duration-blocks: duration-blocks,
        ip-sharing-model: ip-sharing-model,
        status: "pending",
        created-at: burn-block-height,
        responses: (list)
      })
    (ok { proposal-id: proposal-id, sequences-targeted: (len target-sequences) })))

(define-public (respond-to-collaboration
  (proposal-id (buff 32))
  (response (string-ascii 16))
  (counter-terms (optional (string-ascii 512))))
  (let 
    ((proposal (unwrap! (map-get? collaboration-proposals { proposal-id: proposal-id }) ERR-LICENSE-NOT-FOUND))
     (current-responses (get responses proposal))
     (new-response { responder: tx-sender, response: response, timestamp: burn-block-height }))
    (asserts! (is-eq (get status proposal) "pending") ERR-LICENSE-EXPIRED)
    ;; Add response to list (simplified - would need proper list management in production)
    (map-set collaboration-proposals
      { proposal-id: proposal-id }
      (merge proposal {
        responses: (unwrap! (as-max-len? (append current-responses new-response) u10) ERR-INVALID-TERMS)
      }))
    ;; If accepting and this is the proposer's target, update status
    (if (is-eq response "accepted")
      (map-set collaboration-proposals
        { proposal-id: proposal-id }
        (merge proposal { status: "accepted" }))
      true)
    (ok { proposal-id: proposal-id, response: response })))

(define-public (create-revenue-sharing-pool
  (sequence-id (buff 32))
  (initial-shares uint)
  (distribution-frequency uint))
  (let 
    ((pool-id (keccak256 0x9999888877776666555544443333222211110000ffffeeeedddcccbbbaaa9990))
     (initial-participant { participant: tx-sender, shares: initial-shares, joined-at: burn-block-height }))
    (asserts! (> initial-shares u0) ERR-INVALID-TERMS)
    (asserts! (> distribution-frequency u0) ERR-INVALID-TERMS)
    (map-set revenue-sharing-pools
      { pool-id: pool-id }
      {
        sequence-id: sequence-id,
        pool-creator: tx-sender,
        total-shares: initial-shares,
        accumulated-revenue: u0,
        distribution-frequency: distribution-frequency,
        last-distribution: burn-block-height,
        pool-status: "active",
        participants: (list initial-participant)
      })
    (ok { pool-id: pool-id, initial-shares: initial-shares })))

(define-public (join-revenue-pool
  (pool-id (buff 32))
  (share-purchase uint)
  (payment-amount uint))
  (let 
    ((pool (unwrap! (map-get? revenue-sharing-pools { pool-id: pool-id }) ERR-LICENSE-NOT-FOUND))
     (current-participants (get participants pool))
     (new-participant { participant: tx-sender, shares: share-purchase, joined-at: burn-block-height }))
    (asserts! (is-eq (get pool-status pool) "active") ERR-LICENSE-EXPIRED)
    (asserts! (> share-purchase u0) ERR-INVALID-TERMS)
    (try! (stx-transfer? payment-amount tx-sender (get pool-creator pool)))
    ;; Add participant to pool (simplified)
    (map-set revenue-sharing-pools
      { pool-id: pool-id }
      (merge pool {
        total-shares: (+ (get total-shares pool) share-purchase),
        participants: (unwrap! (as-max-len? (append current-participants new-participant) u20) ERR-INVALID-TERMS)
      }))
    (ok { pool-id: pool-id, shares-acquired: share-purchase })))

;; Read-only functions
(define-read-only (get-license-info (license-id (buff 32)))
  (map-get? licensing-agreements { license-id: license-id })
)

(define-read-only (get-marketplace-offer (offer-id (buff 32)))
  (map-get? license-marketplace { offer-id: offer-id })
)

(define-read-only (get-royalty-payment (payment-id (buff 32)))
  (map-get? royalty-payments { payment-id: payment-id })
)

(define-read-only (get-collaboration-proposal (proposal-id (buff 32)))
  (map-get? collaboration-proposals { proposal-id: proposal-id })
)

(define-read-only (get-revenue-pool (pool-id (buff 32)))
  (map-get? revenue-sharing-pools { pool-id: pool-id })
)

(define-read-only (get-marketplace-stats)
  {
    total-licenses: (var-get total-licenses),
    total-royalty-volume: (var-get total-royalty-volume),
    platform-fee-rate: (var-get platform-fee-rate),
    marketplace-paused: (var-get marketplace-paused)
  }
)

;; Administrative functions
(define-public (set-platform-fee-rate (new-rate uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (<= new-rate u1000) ERR-INVALID-TERMS) ;; Max 10%
    (var-set platform-fee-rate new-rate)
    (ok new-rate)))

(define-public (pause-marketplace (paused bool))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (var-set marketplace-paused paused)
    (ok paused)))

(define-public (verify-royalty-payment 
  (payment-id (buff 32))
  (verification-status (string-ascii 16)))
  (let 
    ((payment (unwrap! (map-get? royalty-payments { payment-id: payment-id }) ERR-LICENSE-NOT-FOUND)))
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (map-set royalty-payments
      { payment-id: payment-id }
      (merge payment { verification-status: verification-status }))
    (ok { payment-id: payment-id, status: verification-status })))