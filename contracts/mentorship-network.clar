;; Tokenized Academic Mentorship Network
;; A decentralized platform for verified mentoring sessions with token-based payments

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-amount (err u103))
(define-constant err-insufficient-balance (err u104))
(define-constant err-already-exists (err u105))
(define-constant err-invalid-status (err u106))
(define-constant err-invalid-rating (err u107))
(define-constant err-session-not-completed (err u108))
(define-constant err-already-rated (err u109))
(define-constant err-mentor-not-available (err u110))
(define-constant err-invalid-duration (err u111))
(define-constant err-self-booking (err u112))

;; Token configuration
(define-constant platform-fee-percentage u5) ;; 5% platform fee
(define-constant max-rating u5)
(define-constant min-rating u1)

;; Data Variables
(define-data-var token-supply uint u0)
(define-data-var session-nonce uint u0)
(define-data-var total-platform-fees uint u0)

;; Data Maps

;; Token balances
(define-map token-balances principal uint)

;; Mentor profiles
(define-map mentors
  principal
  {
    expertise: (string-ascii 100),
    hourly-rate: uint,
    total-sessions: uint,
    total-rating-points: uint,
    rating-count: uint,
    is-available: bool,
    registered-at: uint
  }
)

;; Session data
(define-map sessions
  uint
  {
    student: principal,
    mentor: principal,
    duration-hours: uint,
    topic: (string-ascii 200),
    total-cost: uint,
    status: (string-ascii 20),
    created-at: uint,
    completed-at: (optional uint),
    student-rating: (optional uint),
    mentor-rating: (optional uint)
  }
)

;; Student session history
(define-map student-sessions principal (list 100 uint))

;; Mentor session history
(define-map mentor-sessions principal (list 100 uint))

;; Escrow holdings for active sessions
(define-map session-escrow uint uint)

;; Read-only functions

;; Get token balance
(define-read-only (get-balance (account principal))
  (ok (default-to u0 (map-get? token-balances account)))
)

;; Get mentor profile
(define-read-only (get-mentor (mentor-principal principal))
  (ok (map-get? mentors mentor-principal))
)

;; Get session details
(define-read-only (get-session (session-id uint))
  (ok (map-get? sessions session-id))
)

;; Calculate mentor average rating
(define-read-only (get-mentor-rating (mentor-principal principal))
  (match (map-get? mentors mentor-principal)
    mentor-data
      (if (> (get rating-count mentor-data) u0)
        (ok (/ (get total-rating-points mentor-data) (get rating-count mentor-data)))
        (ok u0)
      )
    (err err-not-found)
  )
)

;; Get student sessions
(define-read-only (get-student-session-list (student principal))
  (ok (default-to (list) (map-get? student-sessions student)))
)

;; Get mentor sessions
(define-read-only (get-mentor-session-list (mentor principal))
  (ok (default-to (list) (map-get? mentor-sessions mentor)))
)

;; Get total platform fees collected
(define-read-only (get-platform-fees)
  (ok (var-get total-platform-fees))
)

;; Get current session nonce
(define-read-only (get-session-nonce)
  (ok (var-get session-nonce))
)

;; Check if principal is registered mentor
(define-read-only (is-mentor (principal-check principal))
  (ok (is-some (map-get? mentors principal-check)))
)

;; Get token supply
(define-read-only (get-token-supply)
  (ok (var-get token-supply))
)

;; Public functions

;; Mint tokens (owner only - for bootstrapping)
(define-public (mint-tokens (recipient principal) (amount uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> amount u0) err-invalid-amount)
    (let
      (
        (current-balance (default-to u0 (map-get? token-balances recipient)))
        (new-balance (+ current-balance amount))
      )
      (map-set token-balances recipient new-balance)
      (var-set token-supply (+ (var-get token-supply) amount))
      (ok new-balance)
    )
  )
)

;; Transfer tokens between accounts
(define-public (transfer-tokens (recipient principal) (amount uint))
  (let
    (
      (sender-balance (default-to u0 (map-get? token-balances tx-sender)))
      (recipient-balance (default-to u0 (map-get? token-balances recipient)))
    )
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (>= sender-balance amount) err-insufficient-balance)
    (map-set token-balances tx-sender (- sender-balance amount))
    (map-set token-balances recipient (+ recipient-balance amount))
    (ok true)
  )
)

;; Register as a mentor
(define-public (register-mentor (expertise (string-ascii 100)) (hourly-rate uint))
  (begin
    (asserts! (is-none (map-get? mentors tx-sender)) err-already-exists)
    (asserts! (> hourly-rate u0) err-invalid-amount)
    (map-set mentors tx-sender
      {
        expertise: expertise,
        hourly-rate: hourly-rate,
        total-sessions: u0,
        total-rating-points: u0,
        rating-count: u0,
        is-available: true,
        registered-at: stacks-block-height
      }
    )
    (ok true)
  )
)

;; Update mentor availability
(define-public (set-mentor-availability (available bool))
  (match (map-get? mentors tx-sender)
    mentor-data
      (begin
        (map-set mentors tx-sender (merge mentor-data { is-available: available }))
        (ok true)
      )
    err-not-found
  )
)

;; Update mentor hourly rate
(define-public (update-hourly-rate (new-rate uint))
  (match (map-get? mentors tx-sender)
    mentor-data
      (begin
        (asserts! (> new-rate u0) err-invalid-amount)
        (map-set mentors tx-sender (merge mentor-data { hourly-rate: new-rate }))
        (ok true)
      )
    err-not-found
  )
)

;; Book a mentoring session
(define-public (book-session (mentor principal) (duration-hours uint) (topic (string-ascii 200)))
  (let
    (
      (session-id (+ (var-get session-nonce) u1))
      (student-balance (default-to u0 (map-get? token-balances tx-sender)))
    )
    (asserts! (not (is-eq tx-sender mentor)) err-self-booking)
    (asserts! (> duration-hours u0) err-invalid-duration)
    (match (map-get? mentors mentor)
      mentor-data
        (let
          (
            (total-cost (* (get hourly-rate mentor-data) duration-hours))
            (platform-fee (/ (* total-cost platform-fee-percentage) u100))
            (total-payment (+ total-cost platform-fee))
          )
          (asserts! (get is-available mentor-data) err-mentor-not-available)
          (asserts! (>= student-balance total-payment) err-insufficient-balance)
          ;; Escrow tokens
          (map-set token-balances tx-sender (- student-balance total-payment))
          (map-set session-escrow session-id total-payment)
          ;; Create session
          (map-set sessions session-id
            {
              student: tx-sender,
              mentor: mentor,
              duration-hours: duration-hours,
              topic: topic,
              total-cost: total-cost,
              status: "pending",
              created-at: stacks-block-height,
              completed-at: none,
              student-rating: none,
              mentor-rating: none
            }
          )
          ;; Update session lists
          (let
            (
              (student-list (default-to (list) (map-get? student-sessions tx-sender)))
              (mentor-list (default-to (list) (map-get? mentor-sessions mentor)))
            )
            (map-set student-sessions tx-sender (unwrap-panic (as-max-len? (append student-list session-id) u100)))
            (map-set mentor-sessions mentor (unwrap-panic (as-max-len? (append mentor-list session-id) u100)))
          )
          (var-set session-nonce session-id)
          (ok session-id)
        )
      err-not-found
    )
  )
)

;; Confirm session (mentor accepts)
(define-public (confirm-session (session-id uint))
  (match (map-get? sessions session-id)
    session-data
      (begin
        (asserts! (is-eq tx-sender (get mentor session-data)) err-unauthorized)
        (asserts! (is-eq (get status session-data) "pending") err-invalid-status)
        (map-set sessions session-id (merge session-data { status: "confirmed" }))
        (ok true)
      )
    err-not-found
  )
)

;; Reject session (mentor declines)
(define-public (reject-session (session-id uint))
  (match (map-get? sessions session-id)
    session-data
      (let
        (
          (escrowed-amount (default-to u0 (map-get? session-escrow session-id)))
          (student (get student session-data))
          (student-balance (default-to u0 (map-get? token-balances student)))
        )
        (asserts! (is-eq tx-sender (get mentor session-data)) err-unauthorized)
        (asserts! (is-eq (get status session-data) "pending") err-invalid-status)
        ;; Refund student
        (map-set token-balances student (+ student-balance escrowed-amount))
        (map-delete session-escrow session-id)
        (map-set sessions session-id (merge session-data { status: "rejected" }))
        (ok true)
      )
    err-not-found
  )
)

;; Complete session (both parties must call)
(define-public (complete-session (session-id uint))
  (match (map-get? sessions session-id)
    session-data
      (let
        (
          (is-student (is-eq tx-sender (get student session-data)))
          (is-mentor (is-eq tx-sender (get mentor session-data)))
        )
        (asserts! (or is-student is-mentor) err-unauthorized)
        (asserts! (is-eq (get status session-data) "confirmed") err-invalid-status)
        (map-set sessions session-id (merge session-data { status: "completed", completed-at: (some stacks-block-height) }))
        ;; Release payment to mentor
        (let
          (
            (escrowed-amount (default-to u0 (map-get? session-escrow session-id)))
            (platform-fee (/ (* (get total-cost session-data) platform-fee-percentage) u100))
            (mentor-payment (- escrowed-amount platform-fee))
            (mentor-balance (default-to u0 (map-get? token-balances (get mentor session-data))))
          )
          (map-set token-balances (get mentor session-data) (+ mentor-balance mentor-payment))
          (var-set total-platform-fees (+ (var-get total-platform-fees) platform-fee))
          (map-delete session-escrow session-id)
        )
        ;; Update mentor stats
        (match (map-get? mentors (get mentor session-data))
          mentor-profile
            (map-set mentors (get mentor session-data)
              (merge mentor-profile { total-sessions: (+ (get total-sessions mentor-profile) u1) })
            )
          true
        )
        (ok true)
      )
    err-not-found
  )
)

;; Rate a completed session (student rates mentor)
(define-public (rate-session (session-id uint) (rating uint))
  (match (map-get? sessions session-id)
    session-data
      (begin
        (asserts! (is-eq tx-sender (get student session-data)) err-unauthorized)
        (asserts! (is-eq (get status session-data) "completed") err-session-not-completed)
        (asserts! (is-none (get student-rating session-data)) err-already-rated)
        (asserts! (and (>= rating min-rating) (<= rating max-rating)) err-invalid-rating)
        ;; Update session with rating
        (map-set sessions session-id (merge session-data { student-rating: (some rating) }))
        ;; Update mentor rating stats
        (match (map-get? mentors (get mentor session-data))
          mentor-profile
            (let
              (
                (new-rating-count (+ (get rating-count mentor-profile) u1))
                (new-rating-points (+ (get total-rating-points mentor-profile) rating))
              )
              (map-set mentors (get mentor session-data)
                (merge mentor-profile
                  {
                    total-rating-points: new-rating-points,
                    rating-count: new-rating-count
                  }
                )
              )
              (ok true)
            )
          err-not-found
        )
      )
    err-not-found
  )
)

;; Mentor rates student (optional feedback)
(define-public (mentor-rate-student (session-id uint) (rating uint))
  (match (map-get? sessions session-id)
    session-data
      (begin
        (asserts! (is-eq tx-sender (get mentor session-data)) err-unauthorized)
        (asserts! (is-eq (get status session-data) "completed") err-session-not-completed)
        (asserts! (is-none (get mentor-rating session-data)) err-already-rated)
        (asserts! (and (>= rating min-rating) (<= rating max-rating)) err-invalid-rating)
        (map-set sessions session-id (merge session-data { mentor-rating: (some rating) }))
        (ok true)
      )
    err-not-found
  )
)

;; Withdraw platform fees (owner only)
(define-public (withdraw-platform-fees (recipient principal))
  (let
    (
      (fees (var-get total-platform-fees))
      (recipient-balance (default-to u0 (map-get? token-balances recipient)))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> fees u0) err-invalid-amount)
    (map-set token-balances recipient (+ recipient-balance fees))
    (var-set total-platform-fees u0)
    (ok fees)
  )
)

;; title: mentorship-network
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

