;; title: mine-dao
;; version: 1.0.0
;; summary: Sustainable Mining DAO - Governance for responsible resource extraction
;; description: A comprehensive DAO system for managing sustainable mining operations
;;              with community governance, environmental compliance, and transparent decision-making

;; ===============================
;; CONSTANTS
;; ===============================

;; Error codes
(define-constant ERR_NOT_AUTHORIZED u1000)
(define-constant ERR_ALREADY_REGISTERED u1001)
(define-constant ERR_NOT_MEMBER u1002)
(define-constant ERR_PROPOSAL_NOT_FOUND u1003)
(define-constant ERR_PROPOSAL_EXPIRED u1004)
(define-constant ERR_PROPOSAL_EXECUTED u1005)
(define-constant ERR_ALREADY_VOTED u1006)
(define-constant ERR_INSUFFICIENT_TOKENS u1007)
(define-constant ERR_INVALID_AMOUNT u1008)
(define-constant ERR_VOTING_CLOSED u1009)
(define-constant ERR_QUORUM_NOT_REACHED u1010)
(define-constant ERR_PROPOSAL_FAILED u1011)
(define-constant ERR_INSUFFICIENT_BALANCE u1012)
(define-constant ERR_INVALID_DURATION u1013)
(define-constant ERR_EMERGENCY_PAUSE u1014)

;; Governance parameters
(define-constant PROPOSAL_DEPOSIT u1000000) ;; 1 STX deposit for proposal creation
(define-constant MIN_PROPOSAL_DURATION u144) ;; ~1 day in blocks
(define-constant MAX_PROPOSAL_DURATION u20160) ;; ~2 weeks in blocks
(define-constant QUORUM_THRESHOLD u33) ;; 33% of total tokens required for quorum
(define-constant APPROVAL_THRESHOLD u51) ;; 51% approval required
(define-constant INITIAL_TOKEN_SUPPLY u10000000) ;; 10M governance tokens
(define-constant MEMBER_REGISTRATION_FEE u100000) ;; 0.1 STX registration fee

;; Contract owner (deployer)
(define-constant CONTRACT_OWNER tx-sender)

;; ===============================
;; DATA VARIABLES
;; ===============================

;; Total governance tokens in circulation
(define-data-var total-supply uint u0)

;; Total number of proposals created
(define-data-var proposal-counter uint u0)

;; Total number of registered members
(define-data-var member-count uint u0)

;; Emergency pause flag
(define-data-var contract-paused bool false)

;; Treasury balance
(define-data-var treasury-balance uint u0)

;; ===============================
;; DATA MAPS
;; ===============================

;; Member information
(define-map members
  { address: principal }
  {
    tokens: uint,
    joined-at: uint,
    reputation: uint,
    is-active: bool
  }
)

;; Governance token balances
(define-map token-balances
  { owner: principal }
  { balance: uint }
)

;; Proposal information
(define-map proposals
  { id: uint }
  {
    proposer: principal,
    title: (string-ascii 256),
    description: (string-utf8 1024),
    funding-amount: uint,
    environmental-report: (string-ascii 256),
    created-at: uint,
    voting-end: uint,
    executed: bool,
    yes-votes: uint,
    no-votes: uint,
    total-votes: uint,
    status: (string-ascii 20)
  }
)

;; Vote tracking
(define-map votes
  { proposal-id: uint, voter: principal }
  {
    vote: bool,
    tokens: uint,
    voted-at: uint
  }
)

;; Environmental compliance tracking
(define-map compliance-records
  { proposal-id: uint }
  {
    carbon-footprint: uint,
    renewable-energy-pct: uint,
    waste-management-score: uint,
    compliance-verified: bool,
    verification-date: uint
  }
)

;; Revenue sharing records
(define-map revenue-shares
  { member: principal, period: uint }
  { amount: uint, claimed: bool }
)

;; ===============================
;; PRIVATE FUNCTIONS
;; ===============================

;; Check if contract is paused
(define-private (check-not-paused)
  (begin
    (asserts! (not (var-get contract-paused)) (err ERR_EMERGENCY_PAUSE))
    (ok true)
  )
)

;; Transfer tokens between accounts
(define-private (transfer-tokens (from principal) (to principal) (amount uint))
  (let 
    (
      (from-balance (default-to u0 (get balance (map-get? token-balances { owner: from }))))
      (to-balance (default-to u0 (get balance (map-get? token-balances { owner: to }))))
    )
    (asserts! (>= from-balance amount) (err ERR_INSUFFICIENT_BALANCE))
    (map-set token-balances { owner: from } { balance: (- from-balance amount) })
    (map-set token-balances { owner: to } { balance: (+ to-balance amount) })
    (ok true)
  )
)

;; Calculate total voting power for a proposal
(define-private (calculate-total-voting-power (proposal-id uint))
  (let 
    (
      (proposal-data (unwrap! (map-get? proposals { id: proposal-id }) u0))
    )
    (+ (get yes-votes proposal-data) (get no-votes proposal-data))
  )
)

;; Check if quorum is reached
(define-private (check-quorum (proposal-id uint))
  (let 
    (
      (total-votes (calculate-total-voting-power proposal-id))
      (total-tokens (var-get total-supply))
      (required-votes (/ (* total-tokens QUORUM_THRESHOLD) u100))
    )
    (>= total-votes required-votes)
  )
)

;; Check if proposal is approved
(define-private (check-approval (proposal-id uint))
  (let 
    (
      (proposal-data (unwrap! (map-get? proposals { id: proposal-id }) false))
      (yes-votes (get yes-votes proposal-data))
      (total-votes (+ yes-votes (get no-votes proposal-data)))
      (required-approval (/ (* total-votes APPROVAL_THRESHOLD) u100))
    )
    (>= yes-votes required-approval)
  )
)

;; Update member reputation based on voting participation
(define-private (update-reputation (member principal) (participated bool))
  (let 
    (
      (member-data (unwrap! (map-get? members { address: member }) false))
      (current-reputation (get reputation member-data))
      (new-reputation (if participated (+ current-reputation u1) current-reputation))
    )
    (map-set members
      { address: member }
      (merge member-data { reputation: new-reputation })
    )
    true
  )
)

;; ===============================
;; PUBLIC FUNCTIONS
;; ===============================

;; Initialize the contract with initial token distribution
(define-public (initialize)
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) (err ERR_NOT_AUTHORIZED))
    (asserts! (is-eq (var-get total-supply) u0) (err ERR_ALREADY_REGISTERED))
    (var-set total-supply INITIAL_TOKEN_SUPPLY)
    (map-set token-balances 
      { owner: CONTRACT_OWNER } 
      { balance: INITIAL_TOKEN_SUPPLY }
    )
    (ok true)
  )
)

;; Register as a DAO member
(define-public (register-member)
  (let 
    (
      (member-exists (map-get? members { address: tx-sender }))
    )
    (try! (check-not-paused))
    (asserts! (is-none member-exists) (err ERR_ALREADY_REGISTERED))
    (asserts! (>= (stx-get-balance tx-sender) MEMBER_REGISTRATION_FEE) (err ERR_INSUFFICIENT_BALANCE))
    
    ;; Transfer registration fee to treasury
    (try! (stx-transfer? MEMBER_REGISTRATION_FEE tx-sender (as-contract tx-sender)))
    (var-set treasury-balance (+ (var-get treasury-balance) MEMBER_REGISTRATION_FEE))
    
    ;; Register member
    (map-set members
      { address: tx-sender }
      {
        tokens: u1000, ;; Initial token allocation
        joined-at: stacks-block-height,
        reputation: u0,
        is-active: true
      }
    )
    
    ;; Allocate initial governance tokens
    (map-set token-balances
      { owner: tx-sender }
      { balance: u1000 }
    )
    
    (var-set member-count (+ (var-get member-count) u1))
    (ok true)
  )
)

;; Create a new governance proposal
(define-public (create-proposal 
    (title (string-ascii 256))
    (description (string-utf8 1024))
    (funding-amount uint)
    (environmental-report (string-ascii 256))
    (duration uint)
  )
  (let 
    (
      (proposal-id (+ (var-get proposal-counter) u1))
      (member-data (unwrap! (map-get? members { address: tx-sender }) (err ERR_NOT_MEMBER)))
      (member-balance (default-to u0 (get balance (map-get? token-balances { owner: tx-sender }))))
    )
    (try! (check-not-paused))
    (asserts! (get is-active member-data) (err ERR_NOT_MEMBER))
    (asserts! (>= member-balance PROPOSAL_DEPOSIT) (err ERR_INSUFFICIENT_TOKENS))
    (asserts! (> funding-amount u0) (err ERR_INVALID_AMOUNT))
    (asserts! (and (>= duration MIN_PROPOSAL_DURATION) (<= duration MAX_PROPOSAL_DURATION)) (err ERR_INVALID_DURATION))
    
    ;; Lock proposal deposit
    (try! (transfer-tokens tx-sender (as-contract tx-sender) PROPOSAL_DEPOSIT))
    
    ;; Create proposal
    (map-set proposals
      { id: proposal-id }
      {
        proposer: tx-sender,
        title: title,
        description: description,
        funding-amount: funding-amount,
        environmental-report: environmental-report,
        created-at: stacks-block-height,
        voting-end: (+ stacks-block-height duration),
        executed: false,
        yes-votes: u0,
        no-votes: u0,
        total-votes: u0,
        status: "active"
      }
    )
    
    ;; Initialize compliance record
    (map-set compliance-records
      { proposal-id: proposal-id }
      {
        carbon-footprint: u0,
        renewable-energy-pct: u0,
        waste-management-score: u0,
        compliance-verified: false,
        verification-date: u0
      }
    )
    
    (var-set proposal-counter proposal-id)
    (ok proposal-id)
  )
)

;; Vote on a proposal
(define-public (vote-on-proposal (proposal-id uint) (vote bool) (token-amount uint))
  (let 
    (
      (proposal-data (unwrap! (map-get? proposals { id: proposal-id }) (err ERR_PROPOSAL_NOT_FOUND)))
      (member-data (unwrap! (map-get? members { address: tx-sender }) (err ERR_NOT_MEMBER)))
      (existing-vote (map-get? votes { proposal-id: proposal-id, voter: tx-sender }))
      (member-balance (default-to u0 (get balance (map-get? token-balances { owner: tx-sender }))))
    )
    (try! (check-not-paused))
    (asserts! (get is-active member-data) (err ERR_NOT_MEMBER))
    (asserts! (is-none existing-vote) (err ERR_ALREADY_VOTED))
    (asserts! (<= stacks-block-height (get voting-end proposal-data)) (err ERR_VOTING_CLOSED))
    (asserts! (not (get executed proposal-data)) (err ERR_PROPOSAL_EXECUTED))
    (asserts! (<= token-amount member-balance) (err ERR_INSUFFICIENT_TOKENS))
    (asserts! (> token-amount u0) (err ERR_INVALID_AMOUNT))
    
    ;; Record vote
    (map-set votes
      { proposal-id: proposal-id, voter: tx-sender }
      {
        vote: vote,
        tokens: token-amount,
        voted-at: stacks-block-height
      }
    )
    
    ;; Update proposal vote counts
    (map-set proposals
      { id: proposal-id }
      (merge proposal-data {
        yes-votes: (if vote (+ (get yes-votes proposal-data) token-amount) (get yes-votes proposal-data)),
        no-votes: (if vote (get no-votes proposal-data) (+ (get no-votes proposal-data) token-amount)),
        total-votes: (+ (get total-votes proposal-data) token-amount)
      })
    )
    
    ;; Update member reputation for participation
    (update-reputation tx-sender true)
    
    (ok true)
  )
)

;; Execute an approved proposal
(define-public (execute-proposal (proposal-id uint))
  (let 
    (
      (proposal-data (unwrap! (map-get? proposals { id: proposal-id }) (err ERR_PROPOSAL_NOT_FOUND)))
    )
    (try! (check-not-paused))
    (asserts! (> stacks-block-height (get voting-end proposal-data)) (err ERR_VOTING_CLOSED))
    (asserts! (not (get executed proposal-data)) (err ERR_PROPOSAL_EXECUTED))
    (asserts! (check-quorum proposal-id) (err ERR_QUORUM_NOT_REACHED))
    (asserts! (check-approval proposal-id) (err ERR_PROPOSAL_FAILED))
    
    ;; Mark proposal as executed
    (map-set proposals
      { id: proposal-id }
      (merge proposal-data { 
        executed: true,
        status: "executed"
      })
    )
    
    ;; Transfer funding from treasury
    (let 
      (
        (funding-amount (get funding-amount proposal-data))
        (current-treasury (var-get treasury-balance))
      )
      (if (>= current-treasury funding-amount)
        (begin
          (try! (as-contract (stx-transfer? funding-amount tx-sender (get proposer proposal-data))))
          (var-set treasury-balance (- current-treasury funding-amount))
        )
        false ;; Insufficient treasury funds - proposal approved but not funded
      )
    )
    
    (ok true)
  )
)

;; Update environmental compliance for a proposal
(define-public (update-compliance 
    (proposal-id uint) 
    (carbon-footprint uint) 
    (renewable-energy-pct uint) 
    (waste-management-score uint)
  )
  (let
    (
      (proposal-data (unwrap! (map-get? proposals { id: proposal-id }) (err ERR_PROPOSAL_NOT_FOUND)))
      (compliance-data (unwrap! (map-get? compliance-records { proposal-id: proposal-id }) (err ERR_PROPOSAL_NOT_FOUND)))
    )
    (try! (check-not-paused))
    (asserts! (or 
      (is-eq tx-sender CONTRACT_OWNER)
      (is-eq tx-sender (get proposer proposal-data))
    ) (err ERR_NOT_AUTHORIZED))
    
    ;; Update compliance record
    (map-set compliance-records
      { proposal-id: proposal-id }
      (merge compliance-data {
        carbon-footprint: carbon-footprint,
        renewable-energy-pct: renewable-energy-pct,
        waste-management-score: waste-management-score,
        compliance-verified: true,
        verification-date: stacks-block-height
      })
    )
    
    (ok true)
  )
)

;; Distribute revenue shares to token holders
(define-public (distribute-revenue (period uint) (total-amount uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) (err ERR_NOT_AUTHORIZED))
    (try! (check-not-paused))
    (asserts! (> total-amount u0) (err ERR_INVALID_AMOUNT))
    
    ;; Transfer revenue to contract for distribution
    (try! (stx-transfer? total-amount tx-sender (as-contract tx-sender)))
    (var-set treasury-balance (+ (var-get treasury-balance) total-amount))
    
    (ok true)
  )
)

;; Claim revenue share
(define-public (claim-revenue-share (period uint))
  (let 
    (
      (member-data (unwrap! (map-get? members { address: tx-sender }) (err ERR_NOT_MEMBER)))
      (existing-claim (map-get? revenue-shares { member: tx-sender, period: period }))
      (member-balance (default-to u0 (get balance (map-get? token-balances { owner: tx-sender }))))
      (total-tokens (var-get total-supply))
    )
    (try! (check-not-paused))
    (asserts! (get is-active member-data) (err ERR_NOT_MEMBER))
    (asserts! (or (is-none existing-claim) (not (get claimed (unwrap-panic existing-claim)))) (err ERR_ALREADY_VOTED))
    
    ;; Calculate share based on token ownership
    (let 
      (
        (treasury-amount (var-get treasury-balance))
        (share-amount (/ (* treasury-amount member-balance) total-tokens))
      )
      (asserts! (> share-amount u0) (err ERR_INVALID_AMOUNT))
      (asserts! (>= treasury-amount share-amount) (err ERR_INSUFFICIENT_BALANCE))
      
      ;; Record claim
      (map-set revenue-shares
        { member: tx-sender, period: period }
        { amount: share-amount, claimed: true }
      )
      
      ;; Transfer share
      (try! (as-contract (stx-transfer? share-amount tx-sender tx-sender)))
      (var-set treasury-balance (- treasury-amount share-amount))
      
      (ok share-amount)
    )
  )
)

;; Add funds to treasury
(define-public (donate-to-treasury (amount uint))
  (begin
    (try! (check-not-paused))
    (asserts! (> amount u0) (err ERR_INVALID_AMOUNT))
    (asserts! (>= (stx-get-balance tx-sender) amount) (err ERR_INSUFFICIENT_BALANCE))
    
    ;; Transfer to treasury
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (var-set treasury-balance (+ (var-get treasury-balance) amount))
    
    (ok true)
  )
)

;; Emergency pause function (owner only)
(define-public (emergency-pause)
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) (err ERR_NOT_AUTHORIZED))
    (var-set contract-paused true)
    (ok true)
  )
)

;; Resume operations (owner only)
(define-public (resume-operations)
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) (err ERR_NOT_AUTHORIZED))
    (var-set contract-paused false)
    (ok true)
  )
)

;; ===============================
;; READ-ONLY FUNCTIONS
;; ===============================

;; Get member information
(define-read-only (get-member (address principal))
  (map-get? members { address: address })
)

;; Get token balance
(define-read-only (get-balance (owner principal))
  (default-to u0 (get balance (map-get? token-balances { owner: owner })))
)

;; Get proposal details
(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals { id: proposal-id })
)

;; Get vote information
(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

;; Get compliance record
(define-read-only (get-compliance (proposal-id uint))
  (map-get? compliance-records { proposal-id: proposal-id })
)

;; Get DAO statistics
(define-read-only (get-dao-stats)
  {
    total-supply: (var-get total-supply),
    total-proposals: (var-get proposal-counter),
    member-count: (var-get member-count),
    treasury-balance: (var-get treasury-balance),
    contract-paused: (var-get contract-paused)
  }
)

;; Check if address is a member
(define-read-only (is-member (address principal))
  (match (map-get? members { address: address })
    member-data (get is-active member-data)
    false
  )
)

;; Get proposal status
(define-read-only (get-proposal-status (proposal-id uint))
  (match (map-get? proposals { id: proposal-id })
    proposal-data
      (if (get executed proposal-data)
        "executed"
        (if (> stacks-block-height (get voting-end proposal-data))
          (if (and (check-quorum proposal-id) (check-approval proposal-id))
            "approved"
            "rejected"
          )
          "active"
        )
      )
    "not-found"
  )
)

;; Calculate voting power for proposal
(define-read-only (get-voting-power (proposal-id uint))
  {
    total-votes: (calculate-total-voting-power proposal-id),
    quorum-reached: (check-quorum proposal-id),
    approved: (check-approval proposal-id)
  }
)

;; Calculate environmental impact score
(define-read-only (calculate-environmental-impact (proposal-id uint))
  (match (map-get? compliance-records { proposal-id: proposal-id })
    compliance-data
      (let
        (
          (carbon-score (- u100 (get carbon-footprint compliance-data)))
          (renewable-score (get renewable-energy-pct compliance-data))
          (waste-score (get waste-management-score compliance-data))
          (total-score (/ (+ carbon-score renewable-score waste-score) u3))
        )
        {
          environmental-score: total-score,
          verified: (get compliance-verified compliance-data)
        }
      )
    { environmental-score: u0, verified: false }
  )
)

