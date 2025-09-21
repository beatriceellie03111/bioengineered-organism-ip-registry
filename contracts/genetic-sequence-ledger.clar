;; Genetic Sequence Ledger Contract
;; Records genetic sequences, biological modifications, and synthetic biology designs
;; with cryptographic proof of creation, manages patent filing workflows, and provides 
;; secure storage for sensitive biological IP data

;; Error constants
(define-constant ERR-NOT-AUTHORIZED (err u401))
(define-constant ERR-SEQUENCE-EXISTS (err u402))
(define-constant ERR-SEQUENCE-NOT-FOUND (err u404))
(define-constant ERR-INVALID-SEQUENCE (err u400))
(define-constant ERR-INSUFFICIENT-FUNDS (err u403))
(define-constant ERR-PATENT-PENDING (err u405))
(define-constant ERR-INVALID-PATENT-STATUS (err u406))

;; Contract owner
(define-constant CONTRACT-OWNER tx-sender)

;; Data structures
(define-map genetic-sequences
  { sequence-id: (buff 32) }
  {
    creator: principal,
    sequence-hash: (buff 32),
    organism-type: (string-ascii 64),
    modification-type: (string-ascii 32),
    description: (string-ascii 512),
    creation-timestamp: uint,
    patent-status: (string-ascii 16),
    classification-level: uint, ;; 1-5 security classification
    sequence-length: uint,
    verification-proofs: (buff 128),
    research-data-hash: (buff 32)
  }
)

(define-map patent-applications
  { application-id: (buff 32) }
  {
    sequence-id: (buff 32),
    applicant: principal,
    patent-office: (string-ascii 64),
    application-status: (string-ascii 16),
    filing-date: uint,
    priority-date: uint,
    patent-claims: (string-ascii 1024),
    examination-notes: (string-ascii 512),
    patent-number: (optional (string-ascii 32))
  }
)

(define-map sequence-ownership
  { owner: principal, sequence-id: (buff 32) }
  {
    ownership-percentage: uint,
    acquisition-date: uint,
    ownership-type: (string-ascii 16), ;; "creator", "assignee", "licensee"
    transfer-restrictions: (string-ascii 128),
    royalty-rate: uint
  }
)

(define-map research-collaborations
  { collaboration-id: (buff 32) }
  {
    lead-researcher: principal,
    participating-orgs: (list 10 principal),
    sequence-ids: (list 5 (buff 32)),
    collaboration-terms: (string-ascii 256),
    ip-sharing-agreement: (string-ascii 512),
    start-date: uint,
    end-date: uint,
    funding-amount: uint
  }
)

(define-map biosafety-assessments
  { assessment-id: (buff 32) }
  {
    sequence-id: (buff 32),
    assessor: principal,
    risk-level: uint, ;; 1-10 scale
    containment-requirements: (string-ascii 256),
    regulatory-approval: bool,
    assessment-date: uint,
    expiry-date: uint,
    compliance-notes: (string-ascii 512)
  }
)

;; Registry state
(define-data-var next-sequence-id uint u1)
(define-data-var registration-fee uint u5000000) ;; 5 STX fee
(define-data-var total-sequences uint u0)
(define-data-var patent-application-fee uint u10000000) ;; 10 STX for patent filing
(define-data-var registry-paused bool false)

;; Helper functions
(define-private (generate-sequence-id (creator principal) (sequence-hash (buff 32)))
  (keccak256 sequence-hash)
)

(define-private (generate-application-id (sequence-id (buff 32)) (applicant principal))
  (keccak256 0x1234567890abcdef1234567890abcdef1234567890abcdef1234567890abcdef)
)

(define-private (generate-collaboration-id (lead-researcher principal))
  (keccak256 0xfedcba0987654321fedcba0987654321fedcba0987654321fedcba0987654321)
)

(define-private (validate-sequence-hash (sequence-hash (buff 32)))
  (> (len sequence-hash) u0)
)

(define-private (calculate-patent-priority-score (sequence-id (buff 32)))
  ;; Simplified priority calculation based on sequence characteristics
  (match (map-get? genetic-sequences { sequence-id: sequence-id })
    sequence-data
      (+ (* (get sequence-length sequence-data) u10)
         (* (get classification-level sequence-data) u100))
    u0
  )
)

;; Public functions
(define-public (register-genetic-sequence
  (sequence-hash (buff 32))
  (organism-type (string-ascii 64))
  (modification-type (string-ascii 32))
  (description (string-ascii 512))
  (sequence-length uint)
  (classification-level uint))
  (let 
    ((sequence-id (generate-sequence-id tx-sender sequence-hash))
     (current-height burn-block-height))
    (asserts! (validate-sequence-hash sequence-hash) ERR-INVALID-SEQUENCE)
    (asserts! (is-none (map-get? genetic-sequences { sequence-id: sequence-id })) ERR-SEQUENCE-EXISTS)
    (asserts! (and (>= classification-level u1) (<= classification-level u5)) ERR-INVALID-SEQUENCE)
    (asserts! (not (var-get registry-paused)) ERR-NOT-AUTHORIZED)
    (try! (stx-transfer? (var-get registration-fee) tx-sender CONTRACT-OWNER))
    (map-set genetic-sequences
      { sequence-id: sequence-id }
      {
        creator: tx-sender,
        sequence-hash: sequence-hash,
        organism-type: organism-type,
        modification-type: modification-type,
        description: description,
        creation-timestamp: current-height,
        patent-status: "pending",
        classification-level: classification-level,
        sequence-length: sequence-length,
        verification-proofs: 0x0000000000000000000000000000000000000000000000000000000000000000,
        research-data-hash: sequence-hash
      })
    (map-set sequence-ownership
      { owner: tx-sender, sequence-id: sequence-id }
      {
        ownership-percentage: u10000, ;; 100%
        acquisition-date: current-height,
        ownership-type: "creator",
        transfer-restrictions: "none",
        royalty-rate: u0
      })
    (var-set total-sequences (+ (var-get total-sequences) u1))
    (ok { sequence-id: sequence-id, registration-fee: (var-get registration-fee) })))

(define-public (file-patent-application
  (sequence-id (buff 32))
  (patent-office (string-ascii 64))
  (patent-claims (string-ascii 1024))
  (priority-date uint))
  (let 
    ((application-id (generate-application-id sequence-id tx-sender))
     (sequence-data (unwrap! (map-get? genetic-sequences { sequence-id: sequence-id }) ERR-SEQUENCE-NOT-FOUND))
     (current-height burn-block-height))
    (asserts! (is-eq tx-sender (get creator sequence-data)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get patent-status sequence-data) "pending") ERR-PATENT-PENDING)
    (try! (stx-transfer? (var-get patent-application-fee) tx-sender CONTRACT-OWNER))
    (map-set patent-applications
      { application-id: application-id }
      {
        sequence-id: sequence-id,
        applicant: tx-sender,
        patent-office: patent-office,
        application-status: "submitted",
        filing-date: current-height,
        priority-date: priority-date,
        patent-claims: patent-claims,
        examination-notes: "",
        patent-number: none
      })
    (map-set genetic-sequences
      { sequence-id: sequence-id }
      (merge sequence-data { patent-status: "filed" }))
    (ok { application-id: application-id, priority-score: (calculate-patent-priority-score sequence-id) })))

(define-public (transfer-sequence-ownership
  (sequence-id (buff 32))
  (new-owner principal)
  (ownership-percentage uint)
  (transfer-price uint))
  (let 
    ((sequence-data (unwrap! (map-get? genetic-sequences { sequence-id: sequence-id }) ERR-SEQUENCE-NOT-FOUND))
     (current-ownership (unwrap! (map-get? sequence-ownership { owner: tx-sender, sequence-id: sequence-id }) ERR-NOT-AUTHORIZED))
     (current-height burn-block-height))
    (asserts! (>= (get ownership-percentage current-ownership) ownership-percentage) ERR-NOT-AUTHORIZED)
    (asserts! (> ownership-percentage u0) ERR-INVALID-SEQUENCE)
    (asserts! (<= ownership-percentage u10000) ERR-INVALID-SEQUENCE) ;; Max 100%
    (if (> transfer-price u0)
      (try! (stx-transfer? transfer-price new-owner tx-sender))
      true)
    ;; Update seller's ownership
    (map-set sequence-ownership
      { owner: tx-sender, sequence-id: sequence-id }
      (merge current-ownership {
        ownership-percentage: (- (get ownership-percentage current-ownership) ownership-percentage)
      }))
    ;; Create/update buyer's ownership
    (let ((new-ownership (default-to
      { ownership-percentage: u0, acquisition-date: current-height, ownership-type: "assignee",
        transfer-restrictions: "standard", royalty-rate: u0 }
      (map-get? sequence-ownership { owner: new-owner, sequence-id: sequence-id }))))
      (map-set sequence-ownership
        { owner: new-owner, sequence-id: sequence-id }
        (merge new-ownership {
          ownership-percentage: (+ (get ownership-percentage new-ownership) ownership-percentage),
          acquisition-date: current-height
        })))
    (ok { transferred-percentage: ownership-percentage, to: new-owner, price: transfer-price })))

(define-public (create-research-collaboration
  (participating-orgs (list 10 principal))
  (sequence-ids (list 5 (buff 32)))
  (collaboration-terms (string-ascii 256))
  (ip-sharing-agreement (string-ascii 512))
  (duration-blocks uint)
  (funding-amount uint))
  (let 
    ((collaboration-id (generate-collaboration-id tx-sender))
     (current-height burn-block-height))
    (asserts! (> (len participating-orgs) u0) ERR-INVALID-SEQUENCE)
    (asserts! (> (len sequence-ids) u0) ERR-INVALID-SEQUENCE)
    ;; Verify ownership of all sequences
    (asserts! (fold check-sequence-ownership sequence-ids true) ERR-NOT-AUTHORIZED)
    (if (> funding-amount u0)
      (try! (stx-transfer? funding-amount tx-sender (as-contract tx-sender)))
      true)
    (map-set research-collaborations
      { collaboration-id: collaboration-id }
      {
        lead-researcher: tx-sender,
        participating-orgs: participating-orgs,
        sequence-ids: sequence-ids,
        collaboration-terms: collaboration-terms,
        ip-sharing-agreement: ip-sharing-agreement,
        start-date: current-height,
        end-date: (+ current-height duration-blocks),
        funding-amount: funding-amount
      })
    (ok { collaboration-id: collaboration-id, participants: (len participating-orgs) })))

(define-public (conduct-biosafety-assessment
  (sequence-id (buff 32))
  (risk-level uint)
  (containment-requirements (string-ascii 256))
  (regulatory-approval bool)
  (validity-duration uint))
  (let 
    ((assessment-id (keccak256 0xabcdef1234567890abcdef1234567890abcdef1234567890abcdef1234567890))
     (sequence-data (unwrap! (map-get? genetic-sequences { sequence-id: sequence-id }) ERR-SEQUENCE-NOT-FOUND))
     (current-height burn-block-height))
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED) ;; Only authorized assessors
    (asserts! (and (>= risk-level u1) (<= risk-level u10)) ERR-INVALID-SEQUENCE)
    (map-set biosafety-assessments
      { assessment-id: assessment-id }
      {
        sequence-id: sequence-id,
        assessor: tx-sender,
        risk-level: risk-level,
        containment-requirements: containment-requirements,
        regulatory-approval: regulatory-approval,
        assessment-date: current-height,
        expiry-date: (+ current-height validity-duration),
        compliance-notes: ""
      })
    (ok { assessment-id: assessment-id, risk-level: risk-level, approved: regulatory-approval })))

;; Helper function for collaboration validation
(define-private (check-sequence-ownership (sequence-id (buff 32)) (previous-result bool))
  (and previous-result
    (is-some (map-get? sequence-ownership { owner: tx-sender, sequence-id: sequence-id }))
  )
)

;; Read-only functions
(define-read-only (get-sequence-info (sequence-id (buff 32)))
  (map-get? genetic-sequences { sequence-id: sequence-id })
)

(define-read-only (get-patent-application (application-id (buff 32)))
  (map-get? patent-applications { application-id: application-id })
)

(define-read-only (get-ownership-info (owner principal) (sequence-id (buff 32)))
  (map-get? sequence-ownership { owner: owner, sequence-id: sequence-id })
)

(define-read-only (get-collaboration-info (collaboration-id (buff 32)))
  (map-get? research-collaborations { collaboration-id: collaboration-id })
)

(define-read-only (get-biosafety-assessment (assessment-id (buff 32)))
  (map-get? biosafety-assessments { assessment-id: assessment-id })
)

(define-read-only (get-registry-stats)
  {
    total-sequences: (var-get total-sequences),
    registration-fee: (var-get registration-fee),
    patent-application-fee: (var-get patent-application-fee),
    registry-paused: (var-get registry-paused)
  }
)

;; Administrative functions
(define-public (set-registration-fee (new-fee uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (var-set registration-fee new-fee)
    (ok new-fee)))

(define-public (set-patent-application-fee (new-fee uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (var-set patent-application-fee new-fee)
    (ok new-fee)))

(define-public (pause-registry (paused bool))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (var-set registry-paused paused)
    (ok paused)))

(define-public (update-patent-status 
  (application-id (buff 32))
  (new-status (string-ascii 16))
  (patent-number (optional (string-ascii 32))))
  (let 
    ((application (unwrap! (map-get? patent-applications { application-id: application-id }) ERR-SEQUENCE-NOT-FOUND)))
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (map-set patent-applications
      { application-id: application-id }
      (merge application {
        application-status: new-status,
        patent-number: patent-number
      }))
    (ok { application-id: application-id, status: new-status })))