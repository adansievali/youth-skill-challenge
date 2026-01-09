;; Youth Skill Challenge Platform
;; A decentralized system for students to compete in verified challenges with tokenized rewards

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-params (err u103))
(define-constant err-deadline-passed (err u104))
(define-constant err-challenge-not-active (err u105))
(define-constant err-already-submitted (err u106))
(define-constant err-insufficient-balance (err u107))
(define-constant err-not-verified (err u108))
(define-constant err-already-claimed (err u109))
(define-constant err-not-participant (err u110))
(define-constant err-invalid-score (err u111))
(define-constant err-challenge-full (err u112))

;; Data Variables
(define-data-var challenge-counter uint u0)
(define-data-var student-counter uint u0)
(define-data-var submission-counter uint u0)
(define-data-var platform-fee-percentage uint u5)
(define-data-var total-rewards-distributed uint u0)

;; Data Maps
(define-map challenges
  { challenge-id: uint }
  {
    creator: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    skill-category: (string-ascii 50),
    reward-pool: uint,
    entry-fee: uint,
    max-participants: uint,
    current-participants: uint,
    start-block: uint,
    end-block: uint,
    verification-deadline: uint,
    status: (string-ascii 20),
    winner-count: uint,
    total-submissions: uint,
    min-score-threshold: uint
  }
)

(define-map students
  { student-id: uint }
  {
    address: principal,
    username: (string-ascii 50),
    registration-block: uint,
    total-challenges: uint,
    challenges-won: uint,
    total-rewards: uint,
    skill-rating: uint,
    verified-status: bool,
    active-challenges: uint
  }
)

(define-map student-address-to-id
  { address: principal }
  { student-id: uint }
)

(define-map challenge-participants
  { challenge-id: uint, student-id: uint }
  {
    joined-block: uint,
    entry-paid: bool,
    submission-id: (optional uint),
    final-score: uint,
    rank: uint,
    reward-claimed: bool
  }
)

(define-map submissions
  { submission-id: uint }
  {
    challenge-id: uint,
    student-id: uint,
    submission-hash: (string-ascii 64),
    submission-block: uint,
    verification-status: (string-ascii 20),
    score: uint,
    verifier: (optional principal),
    verification-notes: (string-ascii 200)
  }
)

(define-map challenge-rankings
  { challenge-id: uint, rank: uint }
  { student-id: uint, score: uint }
)

(define-map student-balances
  { student-id: uint }
  { balance: uint }
)

(define-map challenge-verifiers
  { challenge-id: uint, verifier: principal }
  { authorized: bool, verifications-count: uint }
)

;; Private Functions
(define-private (calculate-reward (rank uint) (total-pool uint) (winner-count uint))
  (if (<= rank winner-count)
    (let
      (
        (base-reward (/ total-pool winner-count))
        (rank-multiplier (- (+ winner-count u1) rank))
        (total-multipliers (/ (* winner-count (+ winner-count u1)) u2))
      )
      (/ (* base-reward rank-multiplier) total-multipliers)
    )
    u0
  )
)

(define-private (update-student-rating (student-id uint) (score uint) (challenge-completed bool))
  (let
    (
      (student (unwrap! (map-get? students { student-id: student-id }) false))
      (current-rating (get skill-rating student))
      (rating-adjustment (/ score u10))
      (new-rating (if challenge-completed
        (+ current-rating rating-adjustment)
        current-rating
      ))
    )
    (map-set students
      { student-id: student-id }
      (merge student { skill-rating: new-rating })
    )
    true
  )
)

(define-private (is-challenge-active (challenge-id uint))
  (let
    (
      (challenge (unwrap! (map-get? challenges { challenge-id: challenge-id }) false))
    )
    (and
      (>= burn-block-height (get start-block challenge))
      (<= burn-block-height (get end-block challenge))
      (is-eq (get status challenge) "active")
    )
  )
)

;; Public Functions

;; Student Registration
(define-public (register-student (username (string-ascii 50)))
  (let
    (
      (existing-student (map-get? student-address-to-id { address: tx-sender }))
      (new-student-id (+ (var-get student-counter) u1))
    )
    (asserts! (is-none existing-student) err-already-exists)
    (asserts! (> (len username) u0) err-invalid-params)
    
    (map-set students
      { student-id: new-student-id }
      {
        address: tx-sender,
        username: username,
        registration-block: burn-block-height,
        total-challenges: u0,
        challenges-won: u0,
        total-rewards: u0,
        skill-rating: u100,
        verified-status: false,
        active-challenges: u0
      }
    )
    
    (map-set student-address-to-id
      { address: tx-sender }
      { student-id: new-student-id }
    )
    
    (map-set student-balances
      { student-id: new-student-id }
      { balance: u0 }
    )
    
    (var-set student-counter new-student-id)
    (ok new-student-id)
  )
)

;; Create Challenge
(define-public (create-challenge
    (title (string-ascii 100))
    (description (string-ascii 500))
    (skill-category (string-ascii 50))
    (reward-pool uint)
    (entry-fee uint)
    (max-participants uint)
    (duration-blocks uint)
    (verification-blocks uint)
    (winner-count uint)
    (min-score uint)
  )
  (let
    (
      (new-challenge-id (+ (var-get challenge-counter) u1))
      (start-block (+ burn-block-height u10))
      (end-block (+ start-block duration-blocks))
      (verification-deadline (+ end-block verification-blocks))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> reward-pool u0) err-invalid-params)
    (asserts! (> max-participants u0) err-invalid-params)
    (asserts! (> winner-count u0) err-invalid-params)
    (asserts! (<= winner-count max-participants) err-invalid-params)
    (asserts! (> duration-blocks u0) err-invalid-params)
    
    (map-set challenges
      { challenge-id: new-challenge-id }
      {
        creator: tx-sender,
        title: title,
        description: description,
        skill-category: skill-category,
        reward-pool: reward-pool,
        entry-fee: entry-fee,
        max-participants: max-participants,
        current-participants: u0,
        start-block: start-block,
        end-block: end-block,
        verification-deadline: verification-deadline,
        status: "pending",
        winner-count: winner-count,
        total-submissions: u0,
        min-score-threshold: min-score
      }
    )
    
    (var-set challenge-counter new-challenge-id)
    (ok new-challenge-id)
  )
)

;; Activate Challenge
(define-public (activate-challenge (challenge-id uint))
  (let
    (
      (challenge (unwrap! (map-get? challenges { challenge-id: challenge-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-eq (get status challenge) "pending") err-challenge-not-active)
    
    (map-set challenges
      { challenge-id: challenge-id }
      (merge challenge { status: "active" })
    )
    (ok true)
  )
)

;; Join Challenge
(define-public (join-challenge (challenge-id uint))
  (let
    (
      (challenge (unwrap! (map-get? challenges { challenge-id: challenge-id }) err-not-found))
      (student-lookup (unwrap! (map-get? student-address-to-id { address: tx-sender }) err-not-found))
      (student-id (get student-id student-lookup))
      (student (unwrap! (map-get? students { student-id: student-id }) err-not-found))
      (participant (map-get? challenge-participants { challenge-id: challenge-id, student-id: student-id }))
    )
    (asserts! (is-none participant) err-already-exists)
    (asserts! (< (get current-participants challenge) (get max-participants challenge)) err-challenge-full)
    (asserts! (>= burn-block-height (get start-block challenge)) err-challenge-not-active)
    (asserts! (< burn-block-height (get end-block challenge)) err-deadline-passed)
    (asserts! (is-eq (get status challenge) "active") err-challenge-not-active)
    
    (map-set challenge-participants
      { challenge-id: challenge-id, student-id: student-id }
      {
        joined-block: burn-block-height,
        entry-paid: true,
        submission-id: none,
        final-score: u0,
        rank: u0,
        reward-claimed: false
      }
    )
    
    (map-set challenges
      { challenge-id: challenge-id }
      (merge challenge { current-participants: (+ (get current-participants challenge) u1) })
    )
    
    (map-set students
      { student-id: student-id }
      (merge student {
        total-challenges: (+ (get total-challenges student) u1),
        active-challenges: (+ (get active-challenges student) u1)
      })
    )
    
    (ok true)
  )
)

;; Submit Work
(define-public (submit-work (challenge-id uint) (submission-hash (string-ascii 64)))
  (let
    (
      (challenge (unwrap! (map-get? challenges { challenge-id: challenge-id }) err-not-found))
      (student-lookup (unwrap! (map-get? student-address-to-id { address: tx-sender }) err-not-found))
      (student-id (get student-id student-lookup))
      (participant (unwrap! (map-get? challenge-participants { challenge-id: challenge-id, student-id: student-id }) err-not-participant))
      (new-submission-id (+ (var-get submission-counter) u1))
    )
    (asserts! (is-none (get submission-id participant)) err-already-submitted)
    (asserts! (<= burn-block-height (get end-block challenge)) err-deadline-passed)
    (asserts! (is-eq (get status challenge) "active") err-challenge-not-active)
    (asserts! (> (len submission-hash) u0) err-invalid-params)
    
    (map-set submissions
      { submission-id: new-submission-id }
      {
        challenge-id: challenge-id,
        student-id: student-id,
        submission-hash: submission-hash,
        submission-block: burn-block-height,
        verification-status: "pending",
        score: u0,
        verifier: none,
        verification-notes: ""
      }
    )
    
    (map-set challenge-participants
      { challenge-id: challenge-id, student-id: student-id }
      (merge participant { submission-id: (some new-submission-id) })
    )
    
    (map-set challenges
      { challenge-id: challenge-id }
      (merge challenge { total-submissions: (+ (get total-submissions challenge) u1) })
    )
    
    (var-set submission-counter new-submission-id)
    (ok new-submission-id)
  )
)

;; Verify Submission
(define-public (verify-submission (submission-id uint) (score uint) (notes (string-ascii 200)))
  (let
    (
      (submission (unwrap! (map-get? submissions { submission-id: submission-id }) err-not-found))
      (challenge (unwrap! (map-get? challenges { challenge-id: (get challenge-id submission) }) err-not-found))
      (student-id (get student-id submission))
      (participant (unwrap! (map-get? challenge-participants { challenge-id: (get challenge-id submission), student-id: student-id }) err-not-participant))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= burn-block-height (get verification-deadline challenge)) err-deadline-passed)
    (asserts! (is-eq (get verification-status submission) "pending") err-already-exists)
    (asserts! (<= score u1000) err-invalid-score)
    
    (map-set submissions
      { submission-id: submission-id }
      (merge submission {
        verification-status: "verified",
        score: score,
        verifier: (some tx-sender),
        verification-notes: notes
      })
    )
    
    (map-set challenge-participants
      { challenge-id: (get challenge-id submission), student-id: student-id }
      (merge participant { final-score: score })
    )
    
    (update-student-rating student-id score true)
    (ok true)
  )
)

;; Finalize Challenge and Set Rankings
(define-public (finalize-challenge (challenge-id uint))
  (let
    (
      (challenge (unwrap! (map-get? challenges { challenge-id: challenge-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> burn-block-height (get end-block challenge)) err-challenge-not-active)
    (asserts! (is-eq (get status challenge) "active") err-challenge-not-active)
    
    (map-set challenges
      { challenge-id: challenge-id }
      (merge challenge { status: "completed" })
    )
    (ok true)
  )
)

;; Set Participant Rank
(define-public (set-participant-rank (challenge-id uint) (student-id uint) (rank uint))
  (let
    (
      (challenge (unwrap! (map-get? challenges { challenge-id: challenge-id }) err-not-found))
      (participant (unwrap! (map-get? challenge-participants { challenge-id: challenge-id, student-id: student-id }) err-not-participant))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-eq (get status challenge) "completed") err-challenge-not-active)
    (asserts! (> rank u0) err-invalid-params)
    
    (map-set challenge-participants
      { challenge-id: challenge-id, student-id: student-id }
      (merge participant { rank: rank })
    )
    
    (map-set challenge-rankings
      { challenge-id: challenge-id, rank: rank }
      { student-id: student-id, score: (get final-score participant) }
    )
    
    (ok true)
  )
)

;; Claim Reward
(define-public (claim-reward (challenge-id uint))
  (let
    (
      (challenge (unwrap! (map-get? challenges { challenge-id: challenge-id }) err-not-found))
      (student-lookup (unwrap! (map-get? student-address-to-id { address: tx-sender }) err-not-found))
      (student-id (get student-id student-lookup))
      (student (unwrap! (map-get? students { student-id: student-id }) err-not-found))
      (participant (unwrap! (map-get? challenge-participants { challenge-id: challenge-id, student-id: student-id }) err-not-participant))
      (rank (get rank participant))
      (reward-amount (calculate-reward rank (get reward-pool challenge) (get winner-count challenge)))
      (current-balance (default-to { balance: u0 } (map-get? student-balances { student-id: student-id })))
    )
    (asserts! (is-eq (get status challenge) "completed") err-challenge-not-active)
    (asserts! (not (get reward-claimed participant)) err-already-claimed)
    (asserts! (> rank u0) err-not-verified)
    (asserts! (<= rank (get winner-count challenge)) err-not-verified)
    (asserts! (> reward-amount u0) err-invalid-params)
    
    (map-set challenge-participants
      { challenge-id: challenge-id, student-id: student-id }
      (merge participant { reward-claimed: true })
    )
    
    (map-set student-balances
      { student-id: student-id }
      { balance: (+ (get balance current-balance) reward-amount) }
    )
    
    (map-set students
      { student-id: student-id }
      (merge student {
        total-rewards: (+ (get total-rewards student) reward-amount),
        challenges-won: (+ (get challenges-won student) u1),
        active-challenges: (- (get active-challenges student) u1)
      })
    )
    
    (var-set total-rewards-distributed (+ (var-get total-rewards-distributed) reward-amount))
    (ok reward-amount)
  )
)

;; Withdraw Balance
(define-public (withdraw-balance (amount uint))
  (let
    (
      (student-lookup (unwrap! (map-get? student-address-to-id { address: tx-sender }) err-not-found))
      (student-id (get student-id student-lookup))
      (balance-record (unwrap! (map-get? student-balances { student-id: student-id }) err-not-found))
      (current-balance (get balance balance-record))
    )
    (asserts! (>= current-balance amount) err-insufficient-balance)
    (asserts! (> amount u0) err-invalid-params)
    
    (map-set student-balances
      { student-id: student-id }
      { balance: (- current-balance amount) }
    )
    (ok amount)
  )
)

;; Read-only Functions

(define-read-only (get-challenge (challenge-id uint))
  (map-get? challenges { challenge-id: challenge-id })
)

(define-read-only (get-student (student-id uint))
  (map-get? students { student-id: student-id })
)

(define-read-only (get-student-by-address (address principal))
  (match (map-get? student-address-to-id { address: address })
    lookup (map-get? students { student-id: (get student-id lookup) })
    none
  )
)

(define-read-only (get-submission (submission-id uint))
  (map-get? submissions { submission-id: submission-id })
)

(define-read-only (get-participant (challenge-id uint) (student-id uint))
  (map-get? challenge-participants { challenge-id: challenge-id, student-id: student-id })
)

(define-read-only (get-ranking (challenge-id uint) (rank uint))
  (map-get? challenge-rankings { challenge-id: challenge-id, rank: rank })
)

(define-read-only (get-student-balance (student-id uint))
  (default-to { balance: u0 } (map-get? student-balances { student-id: student-id }))
)

(define-read-only (get-challenge-counter)
  (var-get challenge-counter)
)

(define-read-only (get-student-counter)
  (var-get student-counter)
)

(define-read-only (get-submission-counter)
  (var-get submission-counter)
)

(define-read-only (get-total-rewards-distributed)
  (var-get total-rewards-distributed)
)

(define-read-only (get-platform-stats)
  {
    total-challenges: (var-get challenge-counter),
    total-students: (var-get student-counter),
    total-submissions: (var-get submission-counter),
    total-rewards: (var-get total-rewards-distributed)
  }
)

;; title: skill-challenge-platform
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

