;; ChalkChain.clar
;; Coordinates collaborative academic-content selection,
;; teaching-method adoption, and learning-standard ratification.

;; ============================================================
;; CONSTANTS
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

;; Error codes
(define-constant ERR-NOT-AUTHORIZED        (err u100))
(define-constant ERR-NOT-FOUND             (err u101))
(define-constant ERR-ALREADY-EXISTS        (err u102))
(define-constant ERR-ALREADY-VOTED         (err u103))
(define-constant ERR-VOTING-CLOSED         (err u104))
(define-constant ERR-VOTING-OPEN           (err u105))
(define-constant ERR-INVALID-PARAM         (err u106))
(define-constant ERR-NOT-MEMBER            (err u107))
(define-constant ERR-QUORUM-NOT-MET        (err u108))
(define-constant ERR-ALREADY-RATIFIED      (err u109))
(define-constant ERR-PROPOSAL-REJECTED     (err u110))
(define-constant ERR-INSUFFICIENT-STAKE    (err u111))
(define-constant ERR-STAKE-LOCKED          (err u112))
(define-constant ERR-SELF-VOTE             (err u113))

;; Proposal types
(define-constant PROPOSAL-TYPE-CONTENT  u1)  ;; academic content selection
(define-constant PROPOSAL-TYPE-METHOD   u2)  ;; teaching method adoption
(define-constant PROPOSAL-TYPE-STANDARD u3)  ;; learning standard ratification

;; Proposal statuses
(define-constant STATUS-ACTIVE    u1)
(define-constant STATUS-PASSED    u2)
(define-constant STATUS-REJECTED  u3)
(define-constant STATUS-RATIFIED  u4)
(define-constant STATUS-CANCELLED u5)

;; Voting durations in blocks (~10 min per block on Stacks)
(define-constant VOTING-DURATION-CONTENT  u144)   ;; ~1 day
(define-constant VOTING-DURATION-METHOD   u288)   ;; ~2 days
(define-constant VOTING-DURATION-STANDARD u720)   ;; ~5 days

;; Quorum thresholds (in basis points, 10000 = 100%)
(define-constant QUORUM-CONTENT   u3000)  ;; 30%
(define-constant QUORUM-METHOD    u4000)  ;; 40%
(define-constant QUORUM-STANDARD  u5000)  ;; 50%

;; Approval threshold (basis points of votes cast)
(define-constant APPROVAL-THRESHOLD u6000)  ;; 60%

;; Minimum stake to submit a proposal (in micro-STX)
(define-constant MIN-STAKE-PROPOSAL u1000000)  ;; 1 STX

;; Minimum stake to vote
(define-constant MIN-STAKE-VOTE u100000)  ;; 0.1 STX

;; ============================================================
;; DATA VARS
;; ============================================================

(define-data-var proposal-nonce    uint u0)
(define-data-var member-count      uint u0)
(define-data-var total-staked      uint u0)
(define-data-var catalogue-nonce   uint u0)

;; ============================================================
;; DATA MAPS
;; ============================================================

;; Member registry
(define-map members
  { member: principal }
  {
    joined-at:           uint,   ;; block height when joined
    stake:               uint,   ;; staked micro-STX
    stake-locked-until:  uint,   ;; block height until stake is locked
    proposals-submitted: uint,
    votes-cast:          uint,
    reputation:          uint    ;; reputation score (starts at 100)
  }
)

;; Proposals (content, method, or standard)
(define-map proposals
  { proposal-id: uint }
  {
    proposer:       principal,
    proposal-type:  uint,
    title:          (string-ascii 128),
    description:    (string-ascii 512),
    subject-area:   (string-ascii 64),
    grade-level:    (string-ascii 32),
    reference-uri:  (string-ascii 256),  ;; IPFS CID or URL
    status:         uint,
    votes-for:      uint,
    votes-against:  uint,
    votes-abstain:  uint,
    created-at:     uint,
    voting-ends-at: uint,
    ratified-at:    uint,
    stake-amount:   uint
  }
)

;; Vote records (prevents double voting)
(define-map vote-records
  { proposal-id: uint, voter: principal }
  {
    vote:     uint,   ;; 1 = for, 2 = against, 3 = abstain
    weight:   uint,   ;; voting weight based on stake
    voted-at: uint
  }
)

;; Subject-area index: maps a subject to a list of proposal IDs (up to 20)
(define-map subject-proposals
  { subject-area: (string-ascii 64) }
  { proposal-ids: (list 20 uint) }
)

;; Ratified content catalogue
(define-map ratified-catalogue
  { catalogue-id: uint }
  {
    proposal-id:   uint,
    proposal-type: uint,
    title:         (string-ascii 128),
    subject-area:  (string-ascii 64),
    grade-level:   (string-ascii 32),
    reference-uri: (string-ascii 256),
    ratified-at:   uint,
    ratified-by:   uint  ;; cumulative vote weight that ratified it
  }
)

;; Delegation: a member can delegate their vote weight to another member
(define-map delegations
  { delegator: principal }
  { delegate: principal }
)

;; ============================================================
;; PRIVATE HELPERS
;; ============================================================

(define-private (is-member (who principal))
  (is-some (map-get? members { member: who }))
)

(define-private (get-voting-duration (proposal-type uint))
  (if (is-eq proposal-type PROPOSAL-TYPE-CONTENT)
    VOTING-DURATION-CONTENT
    (if (is-eq proposal-type PROPOSAL-TYPE-METHOD)
      VOTING-DURATION-METHOD
      VOTING-DURATION-STANDARD
    )
  )
)

(define-private (get-quorum-threshold (proposal-type uint))
  (if (is-eq proposal-type PROPOSAL-TYPE-CONTENT)
    QUORUM-CONTENT
    (if (is-eq proposal-type PROPOSAL-TYPE-METHOD)
      QUORUM-METHOD
      QUORUM-STANDARD
    )
  )
)

;; Check if a proposal's voting window is still open
(define-private (voting-is-open (proposal-id uint))
  (match (map-get? proposals { proposal-id: proposal-id })
    p (and
        (is-eq (get status p) STATUS-ACTIVE)
        (<= stacks-block-height (get voting-ends-at p))
      )
    false
  )
)

;; Compute outcome of a proposal after voting closes
(define-private (compute-outcome (proposal-id uint))
  (match (map-get? proposals { proposal-id: proposal-id })
    p
    (let (
      (total-votes (+ (+ (get votes-for p) (get votes-against p)) (get votes-abstain p)))
      (quorum-needed
        (/ (* (var-get total-staked) (get-quorum-threshold (get proposal-type p))) u10000))
    )
      (if (< total-votes quorum-needed)
        STATUS-REJECTED
        (if (>= (* (get votes-for p) u10000)
                 (* total-votes APPROVAL-THRESHOLD))
          STATUS-PASSED
          STATUS-REJECTED
        )
      )
    )
    STATUS-REJECTED
  )
)

;; Attempt to extend stake lock; returns true always (best-effort)
(define-private (lock-stake-until (who principal) (until-block uint))
  (match (map-get? members { member: who })
    m (begin
        (map-set members
          { member: who }
          (merge m {
            stake-locked-until:
              (if (> until-block (get stake-locked-until m))
                until-block
                (get stake-locked-until m))
          })
        )
        true
      )
    false
  )
)

;; ============================================================
;; MEMBER MANAGEMENT
;; ============================================================

;; Join ChalkChain by staking STX
(define-public (join (stake-amount uint))
  (begin
    (asserts! (not (is-member tx-sender)) ERR-ALREADY-EXISTS)
    (asserts! (>= stake-amount MIN-STAKE-VOTE) ERR-INSUFFICIENT-STAKE)
    (try! (stx-transfer? stake-amount tx-sender (as-contract tx-sender)))
    (map-set members
      { member: tx-sender }
      {
        joined-at:           stacks-block-height,
        stake:               stake-amount,
        stake-locked-until:  u0,
        proposals-submitted: u0,
        votes-cast:          u0,
        reputation:          u100
      }
    )
    (var-set member-count (+ (var-get member-count) u1))
    (var-set total-staked  (+ (var-get total-staked) stake-amount))
    (ok true)
  )
)

;; Increase stake
(define-public (add-stake (additional uint))
  (let ((m (unwrap! (map-get? members { member: tx-sender }) ERR-NOT-MEMBER)))
    (asserts! (> additional u0) ERR-INVALID-PARAM)
    (try! (stx-transfer? additional tx-sender (as-contract tx-sender)))
    (map-set members
      { member: tx-sender }
      (merge m { stake: (+ (get stake m) additional) })
    )
    (var-set total-staked (+ (var-get total-staked) additional))
    (ok true)
  )
)

;; Withdraw unlocked stake
(define-public (withdraw-stake (amount uint))
  (let ((m (unwrap! (map-get? members { member: tx-sender }) ERR-NOT-MEMBER)))
    (asserts! (> amount u0) ERR-INVALID-PARAM)
    (asserts! (<= amount (get stake m)) ERR-INSUFFICIENT-STAKE)
    (asserts! (> stacks-block-height (get stake-locked-until m)) ERR-STAKE-LOCKED)
    (try! (as-contract (stx-transfer? amount tx-sender tx-sender)))
    (map-set members
      { member: tx-sender }
      (merge m { stake: (- (get stake m) amount) })
    )
    (var-set total-staked (- (var-get total-staked) amount))
    (ok true)
  )
)

;; Delegate voting power to another member
(define-public (delegate-vote (delegate principal))
  (begin
    (asserts! (is-member tx-sender) ERR-NOT-MEMBER)
    (asserts! (is-member delegate)  ERR-NOT-FOUND)
    (asserts! (not (is-eq tx-sender delegate)) ERR-SELF-VOTE)
    (map-set delegations { delegator: tx-sender } { delegate: delegate })
    (ok true)
  )
)

;; Remove an existing delegation
(define-public (remove-delegation)
  (begin
    (asserts! (is-member tx-sender) ERR-NOT-MEMBER)
    (map-delete delegations { delegator: tx-sender })
    (ok true)
  )
)

;; ============================================================
;; PROPOSAL SUBMISSION
;; ============================================================

(define-private (next-proposal-id)
  (let ((id (+ (var-get proposal-nonce) u1)))
    (var-set proposal-nonce id)
    id
  )
)

(define-private (submit-proposal-impl
    (proposal-type uint)
    (title         (string-ascii 128))
    (description   (string-ascii 512))
    (subject-area  (string-ascii 64))
    (grade-level   (string-ascii 32))
    (reference-uri (string-ascii 256))
    (stake-amount  uint)
  )
  (let (
    (m           (unwrap! (map-get? members { member: tx-sender }) ERR-NOT-MEMBER))
    (id          (next-proposal-id))
    (voting-ends (+ stacks-block-height (get-voting-duration proposal-type)))
  )
    (asserts! (>= stake-amount MIN-STAKE-PROPOSAL) ERR-INSUFFICIENT-STAKE)
    (asserts! (<= stake-amount (get stake m))       ERR-INSUFFICIENT-STAKE)
    (asserts! (or (is-eq proposal-type PROPOSAL-TYPE-CONTENT)
                  (or (is-eq proposal-type PROPOSAL-TYPE-METHOD)
                      (is-eq proposal-type PROPOSAL-TYPE-STANDARD)))
              ERR-INVALID-PARAM)
    ;; Lock proposer stake for the duration of the vote
    (lock-stake-until tx-sender voting-ends)
    (map-set proposals
      { proposal-id: id }
      {
        proposer:       tx-sender,
        proposal-type:  proposal-type,
        title:          title,
        description:    description,
        subject-area:   subject-area,
        grade-level:    grade-level,
        reference-uri:  reference-uri,
        status:         STATUS-ACTIVE,
        votes-for:      u0,
        votes-against:  u0,
        votes-abstain:  u0,
        created-at:     stacks-block-height,
        voting-ends-at: voting-ends,
        ratified-at:    u0,
        stake-amount:   stake-amount
      }
    )
    ;; Update proposer stats
    (map-set members
      { member: tx-sender }
      (merge m { proposals-submitted: (+ (get proposals-submitted m) u1) })
    )
    ;; Index by subject area (best-effort; silently skips if list is full)
    (match (map-get? subject-proposals { subject-area: subject-area })
      existing
      (match (as-max-len? (append (get proposal-ids existing) id) u20)
        new-list
        (map-set subject-proposals
          { subject-area: subject-area }
          { proposal-ids: new-list }
        )
        false  ;; list full - skip silently
      )
      ;; No existing entry - create one
      (map-set subject-proposals
        { subject-area: subject-area }
        { proposal-ids: (list id) }
      )
    )
    (ok id)
  )
)

;; Submit an academic content selection proposal
(define-public (submit-content-proposal
    (title         (string-ascii 128))
    (description   (string-ascii 512))
    (subject-area  (string-ascii 64))
    (grade-level   (string-ascii 32))
    (reference-uri (string-ascii 256))
    (stake-amount  uint)
  )
  (submit-proposal-impl
    PROPOSAL-TYPE-CONTENT
    title description subject-area grade-level reference-uri stake-amount
  )
)

;; Submit a teaching-method adoption proposal
(define-public (submit-method-proposal
    (title         (string-ascii 128))
    (description   (string-ascii 512))
    (subject-area  (string-ascii 64))
    (grade-level   (string-ascii 32))
    (reference-uri (string-ascii 256))
    (stake-amount  uint)
  )
  (submit-proposal-impl
    PROPOSAL-TYPE-METHOD
    title description subject-area grade-level reference-uri stake-amount
  )
)

;; Submit a learning-standard ratification proposal
(define-public (submit-standard-proposal
    (title         (string-ascii 128))
    (description   (string-ascii 512))
    (subject-area  (string-ascii 64))
    (grade-level   (string-ascii 32))
    (reference-uri (string-ascii 256))
    (stake-amount  uint)
  )
  (submit-proposal-impl
    PROPOSAL-TYPE-STANDARD
    title description subject-area grade-level reference-uri stake-amount
  )
)

;; Cancel own proposal while it is still active
(define-public (cancel-proposal (proposal-id uint))
  (let ((p (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR-NOT-FOUND)))
    (asserts! (is-eq tx-sender (get proposer p)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status p) STATUS-ACTIVE) ERR-VOTING-CLOSED)
    (map-set proposals
      { proposal-id: proposal-id }
      (merge p { status: STATUS-CANCELLED })
    )
    (ok true)
  )
)

;; ============================================================
;; VOTING
;; ============================================================

;; vote-choice: 1 = for, 2 = against, 3 = abstain
(define-public (cast-vote (proposal-id uint) (vote-choice uint))
  (let (
    (m (unwrap! (map-get? members { member: tx-sender }) ERR-NOT-MEMBER))
    (p (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR-NOT-FOUND))
  )
    (asserts! (is-eq (get status p) STATUS-ACTIVE) ERR-VOTING-CLOSED)
    (asserts! (<= stacks-block-height (get voting-ends-at p)) ERR-VOTING-CLOSED)
    (asserts! (is-none (map-get? vote-records { proposal-id: proposal-id, voter: tx-sender }))
              ERR-ALREADY-VOTED)
    (asserts! (>= (get stake m) MIN-STAKE-VOTE) ERR-INSUFFICIENT-STAKE)
    (asserts! (or (is-eq vote-choice u1)
                  (or (is-eq vote-choice u2) (is-eq vote-choice u3)))
              ERR-INVALID-PARAM)
    ;; Proposers cannot vote on their own proposals
    (asserts! (not (is-eq tx-sender (get proposer p))) ERR-SELF-VOTE)
    (let ((weight (get stake m)))
      ;; Record vote
      (map-set vote-records
        { proposal-id: proposal-id, voter: tx-sender }
        { vote: vote-choice, weight: weight, voted-at: stacks-block-height }
      )
      ;; Update tally
      (map-set proposals
        { proposal-id: proposal-id }
        (merge p {
          votes-for:
            (if (is-eq vote-choice u1)
              (+ (get votes-for p) weight)
              (get votes-for p)),
          votes-against:
            (if (is-eq vote-choice u2)
              (+ (get votes-against p) weight)
              (get votes-against p)),
          votes-abstain:
            (if (is-eq vote-choice u3)
              (+ (get votes-abstain p) weight)
              (get votes-abstain p))
        })
      )
      ;; Update member vote count
      (map-set members
        { member: tx-sender }
        (merge m { votes-cast: (+ (get votes-cast m) u1) })
      )
      (ok true)
    )
  )
)

;; ============================================================
;; FINALISATION
;; ============================================================

;; Finalize a proposal once its voting window has closed.
;; Anyone may call this to settle the outcome.
(define-public (finalize-proposal (proposal-id uint))
  (let ((p (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR-NOT-FOUND)))
    (asserts! (is-eq (get status p) STATUS-ACTIVE) ERR-VOTING-CLOSED)
    (asserts! (> stacks-block-height (get voting-ends-at p)) ERR-VOTING-OPEN)
    (let ((outcome (compute-outcome proposal-id)))
      (map-set proposals
        { proposal-id: proposal-id }
        (merge p { status: outcome })
      )
      ;; Award reputation to proposer when proposal passes
      (if (is-eq outcome STATUS-PASSED)
        (match (map-get? members { member: (get proposer p) })
          pm (map-set members
               { member: (get proposer p) }
               (merge pm { reputation: (+ (get reputation pm) u10) })
             )
          false
        )
        false
      )
      (ok outcome)
    )
  )
)

;; Ratify a passed proposal and add it to the permanent catalogue.
;; Any member can trigger ratification once a proposal has STATUS-PASSED.
(define-public (ratify-proposal (proposal-id uint))
  (let ((p (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR-NOT-FOUND)))
    (asserts! (is-member tx-sender) ERR-NOT-MEMBER)
    (asserts! (is-eq (get status p) STATUS-PASSED) ERR-PROPOSAL-REJECTED)
    (let ((cat-id (+ (var-get catalogue-nonce) u1)))
      (var-set catalogue-nonce cat-id)
      (map-set ratified-catalogue
        { catalogue-id: cat-id }
        {
          proposal-id:   proposal-id,
          proposal-type: (get proposal-type p),
          title:         (get title p),
          subject-area:  (get subject-area p),
          grade-level:   (get grade-level p),
          reference-uri: (get reference-uri p),
          ratified-at:   stacks-block-height,
          ratified-by:   (get votes-for p)
        }
      )
      (map-set proposals
        { proposal-id: proposal-id }
        (merge p { status: STATUS-RATIFIED, ratified-at: stacks-block-height })
      )
      ;; Further boost proposer reputation upon ratification
      (match (map-get? members { member: (get proposer p) })
        pm (map-set members
             { member: (get proposer p) }
             (merge pm { reputation: (+ (get reputation pm) u25) })
           )
        false
      )
      (ok cat-id)
    )
  )
)

;; ============================================================
;; ADMIN
;; ============================================================

;; Owner can remove a malicious member and slash their stake.
;; Slashed funds remain in the contract as a treasury reserve.
(define-public (slash-member (target principal) (reason (string-ascii 128)))
  (let ((m (unwrap! (map-get? members { member: target }) ERR-NOT-FOUND)))
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (let ((slashed (get stake m)))
      (var-set total-staked (- (var-get total-staked) slashed))
      (var-set member-count  (- (var-get member-count) u1))
      (map-delete members { member: target })
      (ok slashed)
    )
  )
)

;; Owner can withdraw treasury (slashed funds) to a recipient
(define-public (withdraw-treasury (amount uint) (recipient principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (> amount u0) ERR-INVALID-PARAM)
    (try! (as-contract (stx-transfer? amount tx-sender recipient)))
    (ok true)
  )
)

;; ============================================================
;; READ-ONLY FUNCTIONS
;; ============================================================

(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals { proposal-id: proposal-id })
)

(define-read-only (get-member (who principal))
  (map-get? members { member: who })
)

(define-read-only (get-vote-record (proposal-id uint) (voter principal))
  (map-get? vote-records { proposal-id: proposal-id, voter: voter })
)

(define-read-only (get-catalogue-entry (catalogue-id uint))
  (map-get? ratified-catalogue { catalogue-id: catalogue-id })
)

(define-read-only (get-subject-proposals (subject-area (string-ascii 64)))
  (map-get? subject-proposals { subject-area: subject-area })
)

(define-read-only (get-delegation (delegator principal))
  (map-get? delegations { delegator: delegator })
)

(define-read-only (get-stats)
  {
    total-members:   (var-get member-count),
    total-staked:    (var-get total-staked),
    total-proposals: (var-get proposal-nonce),
    total-ratified:  (var-get catalogue-nonce)
  }
)

(define-read-only (is-voting-open (proposal-id uint))
  (voting-is-open proposal-id)
)

;; Preview the current outcome of any proposal (live tally)
(define-read-only (preview-outcome (proposal-id uint))
  (match (map-get? proposals { proposal-id: proposal-id })
    p
    (let (
      (total-votes
        (+ (+ (get votes-for p) (get votes-against p)) (get votes-abstain p)))
      (quorum-needed
        (/ (* (var-get total-staked)
              (get-quorum-threshold (get proposal-type p)))
           u10000))
      (for-pct
        (if (> total-votes u0)
          (/ (* (get votes-for p) u10000) total-votes)
          u0))
    )
      (ok {
        status:           (get status p),
        votes-for:        (get votes-for p),
        votes-against:    (get votes-against p),
        votes-abstain:    (get votes-abstain p),
        total-votes:      total-votes,
        quorum-needed:    quorum-needed,
        quorum-met:       (>= total-votes quorum-needed),
        for-pct-bps:      for-pct,
        would-pass:       (and (>= total-votes quorum-needed)
                               (>= for-pct APPROVAL-THRESHOLD)),
        blocks-remaining:
          (if (> (get voting-ends-at p) stacks-block-height)
            (- (get voting-ends-at p) stacks-block-height)
            u0)
      })
    )
    ERR-NOT-FOUND
  )
)

;; Check whether a member is eligible to submit a new proposal
(define-read-only (can-submit-proposal (who principal))
  (match (map-get? members { member: who })
    m (ok {
        eligible:     (and (>= (get stake m) MIN-STAKE-PROPOSAL)
                           (> stacks-block-height (get stake-locked-until m))),
        stake:        (get stake m),
        locked-until: (get stake-locked-until m)
      })
    ERR-NOT-MEMBER
  )
)
