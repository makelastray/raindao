;; Community Rainfall DAO - Smart Contract for Water Project Funding
;; A decentralized organization for pooling funds and voting on water infrastructure projects

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u100))
(define-constant ERR_ALREADY_MEMBER (err u101))
(define-constant ERR_NOT_MEMBER (err u102))
(define-constant ERR_INSUFFICIENT_FUNDS (err u103))
(define-constant ERR_PROPOSAL_NOT_FOUND (err u104))
(define-constant ERR_PROPOSAL_EXPIRED (err u105))
(define-constant ERR_ALREADY_VOTED (err u106))
(define-constant ERR_PROPOSAL_NOT_ACTIVE (err u107))
(define-constant ERR_PROPOSAL_NOT_APPROVED (err u108))
(define-constant ERR_PROJECT_NOT_FOUND (err u109))
(define-constant ERR_INVALID_STATUS (err u110))

;; Minimum contribution to join DAO (in microSTX)
(define-constant MIN_CONTRIBUTION u1000000) ;; 1 STX

;; Voting period in blocks (approximately 7 days)
(define-constant VOTING_PERIOD u1008)

;; Proposal status constants
(define-constant PROPOSAL_ACTIVE u1)
(define-constant PROPOSAL_APPROVED u2)
(define-constant PROPOSAL_REJECTED u3)
(define-constant PROPOSAL_EXECUTED u4)

;; Project status constants
(define-constant PROJECT_PLANNING u1)
(define-constant PROJECT_IN_PROGRESS u2)
(define-constant PROJECT_COMPLETED u3)
(define-constant PROJECT_CANCELLED u4)

;; Data Variables
(define-data-var next-proposal-id uint u1)
(define-data-var next-project-id uint u1)
(define-data-var total-members uint u0)
(define-data-var total-funds uint u0)

;; Data Maps

;; Member information
(define-map members
  principal
  {
    contribution: uint,
    join-block: uint,
    is-active: bool
  }
)

;; Proposals for water projects
(define-map proposals
  uint
  {
    proposer: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    funding-amount: uint,
    created-at: uint,
    voting-ends-at: uint,
    votes-for: uint,
    votes-against: uint,
    status: uint,
    project-id: (optional uint)
  }
)

;; Voting records
(define-map votes
  {proposal-id: uint, voter: principal}
  {vote: bool, block-height: uint}
)

;; Water projects tracking
(define-map projects
  uint
  {
    proposal-id: uint,
    title: (string-ascii 100),
    description: (string-ascii 500),
    allocated-funds: uint,
    spent-funds: uint,
    status: uint,
    created-at: uint,
    completed-at: (optional uint),
    milestones: (list 10 (string-ascii 200))
  }
)

;; Project milestone tracking
(define-map project-updates
  {project-id: uint, update-id: uint}
  {
    description: (string-ascii 300),
    timestamp: uint,
    updater: principal
  }
)

;; Helper Functions

;; Check if user is a member
(define-read-only (is-member (user principal))
  (match (map-get? members user)
    member-data (get is-active member-data)
    false
  )
)

;; Get member information
(define-read-only (get-member-info (member principal))
  (map-get? members member)
)

;; Get total DAO funds
(define-read-only (get-total-funds)
  (var-get total-funds)
)

;; Get total members count
(define-read-only (get-total-members)
  (var-get total-members)
)

;; Get proposal details
(define-read-only (get-proposal-details (proposal-id uint))
  (map-get? proposals proposal-id)
)

;; Get project status
(define-read-only (get-project-status (project-id uint))
  (map-get? projects project-id)
)

;; Check if user has voted on proposal
(define-read-only (has-voted (proposal-id uint) (voter principal))
  (is-some (map-get? votes {proposal-id: proposal-id, voter: voter}))
)

;; Get vote details
(define-read-only (get-vote-details (proposal-id uint) (voter principal))
  (map-get? votes {proposal-id: proposal-id, voter: voter})
)

;; Public Functions

;; Join the DAO by contributing funds
(define-public (join-dao (contribution uint))
  (let (
    (sender tx-sender)
    (current-block stacks-block-height)
  )
    ;; Check if user is already a member
    (asserts! (not (is-member sender)) ERR_ALREADY_MEMBER)
    
    ;; Check minimum contribution
    (asserts! (>= contribution MIN_CONTRIBUTION) ERR_INSUFFICIENT_FUNDS)
    
    ;; Transfer funds to contract
    (try! (stx-transfer? contribution sender (as-contract tx-sender)))
    
    ;; Add member to map
    (map-set members sender {
      contribution: contribution,
      join-block: current-block,
      is-active: true
    })
    
    ;; Update totals
    (var-set total-members (+ (var-get total-members) u1))
    (var-set total-funds (+ (var-get total-funds) contribution))
    
    (ok true)
  )
)

;; Create a new proposal for a water project
(define-public (create-proposal
  (title (string-ascii 100))
  (description (string-ascii 500))
  (funding-amount uint)
)
  (let (
    (sender tx-sender)
    (proposal-id (var-get next-proposal-id))
    (current-block stacks-block-height)
    (voting-end (+ current-block VOTING_PERIOD))
  )
    ;; Check if sender is a member
    (asserts! (is-member sender) ERR_NOT_MEMBER)
    
    ;; Check if DAO has sufficient funds
    (asserts! (<= funding-amount (var-get total-funds)) ERR_INSUFFICIENT_FUNDS)
    
    ;; Create proposal
    (map-set proposals proposal-id {
      proposer: sender,
      title: title,
      description: description,
      funding-amount: funding-amount,
      created-at: current-block,
      voting-ends-at: voting-end,
      votes-for: u0,
      votes-against: u0,
      status: PROPOSAL_ACTIVE,
      project-id: none
    })
    
    ;; Increment proposal ID
    (var-set next-proposal-id (+ proposal-id u1))
    
    (ok proposal-id)
  )
)

;; Vote on a proposal
(define-public (vote-on-proposal (proposal-id uint) (vote-for bool))
  (let (
    (sender tx-sender)
    (current-block stacks-block-height)
  )
    ;; Check if sender is a member
    (asserts! (is-member sender) ERR_NOT_MEMBER)
    
    ;; Get proposal data
    (match (map-get? proposals proposal-id)
      proposal-data
      (begin
        ;; Check if proposal is still active
        (asserts! (is-eq (get status proposal-data) PROPOSAL_ACTIVE) ERR_PROPOSAL_NOT_ACTIVE)
        
        ;; Check if voting period hasn't expired
        (asserts! (<= current-block (get voting-ends-at proposal-data)) ERR_PROPOSAL_EXPIRED)
        
        ;; Check if user hasn't already voted
        (asserts! (not (has-voted proposal-id sender)) ERR_ALREADY_VOTED)
        
        ;; Record the vote
        (map-set votes
          {proposal-id: proposal-id, voter: sender}
          {vote: vote-for, block-height: current-block}
        )
        
        ;; Update proposal vote counts
        (if vote-for
          (map-set proposals proposal-id
            (merge proposal-data {votes-for: (+ (get votes-for proposal-data) u1)})
          )
          (map-set proposals proposal-id
            (merge proposal-data {votes-against: (+ (get votes-against proposal-data) u1)})
          )
        )
        
        (ok true)
      )
      ERR_PROPOSAL_NOT_FOUND
    )
  )
)

;; Execute an approved proposal
(define-public (execute-proposal (proposal-id uint))
  (let (
    (sender tx-sender)
    (current-block stacks-block-height)
  )
    ;; Get proposal data
    (match (map-get? proposals proposal-id)
      proposal-data
      (let (
        (votes-for (get votes-for proposal-data))
        (votes-against (get votes-against proposal-data))
        (total-votes (+ votes-for votes-against))
        (project-id (var-get next-project-id))
      )
        ;; Check if voting period has ended
        (asserts! (> current-block (get voting-ends-at proposal-data)) ERR_PROPOSAL_NOT_ACTIVE)
        
        ;; Check if proposal is still in active status
        (asserts! (is-eq (get status proposal-data) PROPOSAL_ACTIVE) ERR_PROPOSAL_NOT_ACTIVE)
        
        ;; Check if proposal has majority approval (more votes for than against)
        (if (and (> votes-for votes-against) (> total-votes u0))
          (begin
            ;; Mark proposal as approved and executed
            (map-set proposals proposal-id
              (merge proposal-data {
                status: PROPOSAL_EXECUTED,
                project-id: (some project-id)
              })
            )
            
            ;; Create corresponding project
            (map-set projects project-id {
              proposal-id: proposal-id,
              title: (get title proposal-data),
              description: (get description proposal-data),
              allocated-funds: (get funding-amount proposal-data),
              spent-funds: u0,
              status: PROJECT_PLANNING,
              created-at: current-block,
              completed-at: none,
              milestones: (list)
            })
            
            ;; Update project counter
            (var-set next-project-id (+ project-id u1))
            
            (ok project-id)
          )
          (begin
            ;; Mark proposal as rejected
            (map-set proposals proposal-id
              (merge proposal-data {status: PROPOSAL_REJECTED})
            )
            ERR_PROPOSAL_NOT_APPROVED
          )
        )
      )
      ERR_PROPOSAL_NOT_FOUND
    )
  )
)

;; Update project status (only by DAO members)
(define-public (update-project-status (project-id uint) (new-status uint) (milestone (string-ascii 200)))
  (let (
    (sender tx-sender)
    (current-block stacks-block-height)
  )
    ;; Check if sender is a member
    (asserts! (is-member sender) ERR_NOT_MEMBER)
    
    ;; Validate status
    (asserts! (and (>= new-status u1) (<= new-status u4)) ERR_INVALID_STATUS)
    
    ;; Get project data
    (match (map-get? projects project-id)
      project-data
      (let (
        (current-milestones (get milestones project-data))
        (updated-milestones (if (> (len milestone) u0)
                              (unwrap! (as-max-len? (append current-milestones milestone) u10) ERR_INVALID_STATUS)
                              current-milestones))
      )
        ;; Update project
        (map-set projects project-id
          (merge project-data {
            status: new-status,
            milestones: updated-milestones,
            completed-at: (if (is-eq new-status PROJECT_COMPLETED)
                           (some current-block)
                           (get completed-at project-data))
          })
        )
        
        (ok true)
      )
      ERR_PROJECT_NOT_FOUND
    )
  )
)

;; Withdraw funds for project expenses (simplified for demo)
(define-public (withdraw-project-funds (project-id uint) (amount uint) (recipient principal))
  (let (
    (sender tx-sender)
  )
    ;; Only contract owner can withdraw for now (simplified)
    (asserts! (is-eq sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    
    ;; Get project data
    (match (map-get? projects project-id)
      project-data
      (let (
        (available-funds (- (get allocated-funds project-data) (get spent-funds project-data)))
      )
        ;; Check if sufficient funds available
        (asserts! (<= amount available-funds) ERR_INSUFFICIENT_FUNDS)
        
        ;; Transfer funds
        (try! (as-contract (stx-transfer? amount tx-sender recipient)))
        
        ;; Update project spent funds
        (map-set projects project-id
          (merge project-data {
            spent-funds: (+ (get spent-funds project-data) amount)
          })
        )
        
        ;; Update total funds
        (var-set total-funds (- (var-get total-funds) amount))
        
        (ok true)
      )
      ERR_PROJECT_NOT_FOUND
    )
  )
)

;; Emergency function to toggle member status (only owner)
(define-public (toggle-member-status (member principal))
  (let (
    (sender tx-sender)
  )
    ;; Only contract owner
    (asserts! (is-eq sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    
    ;; Get member data
    (match (map-get? members member)
      member-data
      (begin
        ;; Toggle active status
        (map-set members member
          (merge member-data {is-active: (not (get is-active member-data))})
        )
        (ok true)
      )
      ERR_NOT_MEMBER
    )
  )
)

;; Get all proposals (read-only helper for frontend)
(define-read-only (get-proposals-summary (start-id uint) (count uint))
  (let (
    (end-id (+ start-id count))
    (current-id start-id)
  )
    ;; This is simplified - in practice you'd want pagination
    (ok {start: start-id, count: count})
  )
)

;; Get member voting power (simplified - equal voting for all members)
(define-read-only (get-voting-power (member principal))
  (if (is-member member) u1 u0)
)

;; Get contract balance
(define-read-only (get-contract-balance)
  (stx-get-balance (as-contract tx-sender))
)

;; Check if proposal voting period has ended
(define-read-only (is-voting-ended (proposal-id uint))
  (match (map-get? proposals proposal-id)
    proposal-data (> stacks-block-height (get voting-ends-at proposal-data))
    false
  )
)

;; Get proposal vote summary
(define-read-only (get-proposal-votes (proposal-id uint))
  (match (map-get? proposals proposal-id)
    proposal-data
    (some {
      votes-for: (get votes-for proposal-data),
      votes-against: (get votes-against proposal-data),
      total-votes: (+ (get votes-for proposal-data) (get votes-against proposal-data))
    })
    none
  )
)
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

