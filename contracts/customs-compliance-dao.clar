(define-constant CONTRACT_OWNER tx-sender)

(define-constant ERR_NOT_AUTHORIZED (err u100))
(define-constant ERR_ALREADY_MEMBER (err u101))
(define-constant ERR_NOT_MEMBER (err u102))
(define-constant ERR_INVALID_PROPOSAL (err u103))
(define-constant ERR_PROPOSAL_NOT_FOUND (err u104))
(define-constant ERR_VOTING_ENDED (err u105))
(define-constant ERR_ALREADY_VOTED (err u106))
(define-constant ERR_INSUFFICIENT_VOTES (err u107))
(define-constant ERR_CANNOT_DELEGATE_TO_SELF (err u108))
(define-constant ERR_INVALID_DELEGATE (err u109))

(define-data-var proposal-counter uint u0)
(define-data-var standard-counter uint u0)
(define-data-var min-voting-period uint u1440)
(define-data-var quorum-threshold uint u3)

(define-map members 
    principal 
    {
        community-name: (string-ascii 100),
        registered-at: uint,
        voting-power: uint
    }
)

(define-map proposals
    uint
    {
        title: (string-ascii 200),
        description: (string-ascii 500),
        standard-type: (string-ascii 50),
        proposer: principal,
        created-at: uint,
        voting-end: uint,
        yes-votes: uint,
        no-votes: uint,
        executed: bool
    }
)

(define-map votes
    {proposal-id: uint, voter: principal}
    {vote: bool, voting-power: uint}
)

(define-map delegations
    principal
    {delegate-to: principal, delegated-at: uint}
)

(define-map logistics-standards
    uint
    {
        title: (string-ascii 200),
        content: (string-ascii 1000),
        standard-type: (string-ascii 50),
        adopted-at: uint,
        proposal-id: uint
    }
)

(define-public (register-community (community-name (string-ascii 100)))
    (let
        (
            (sender tx-sender)
        )
        (asserts! (is-none (map-get? members sender)) ERR_ALREADY_MEMBER)
        (map-set members sender {
            community-name: community-name,
            registered-at: stacks-block-height,
            voting-power: u1
        })
        (ok true)
    )
)

(define-public (create-proposal 
    (title (string-ascii 200))
    (description (string-ascii 500))
    (standard-type (string-ascii 50))
)
    (let
        (
            (sender tx-sender)
            (new-id (+ (var-get proposal-counter) u1))
            (member-info (unwrap! (map-get? members sender) ERR_NOT_MEMBER))
            (voting-end (+ stacks-block-height (var-get min-voting-period)))
        )
        (map-set proposals new-id {
            title: title,
            description: description,
            standard-type: standard-type,
            proposer: sender,
            created-at: stacks-block-height,
            voting-end: voting-end,
            yes-votes: u0,
            no-votes: u0,
            executed: false
        })
        (var-set proposal-counter new-id)
        (ok new-id)
    )
)

(define-public (vote (proposal-id uint) (support bool))
    (let
        (
            (sender tx-sender)
            (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
            (member-info (unwrap! (map-get? members sender) ERR_NOT_MEMBER))
            (vote-key {proposal-id: proposal-id, voter: sender})
            (effective-power (get-effective-voting-power sender))
        )
        (asserts! (<= stacks-block-height (get voting-end proposal)) ERR_VOTING_ENDED)
        (asserts! (is-none (map-get? votes vote-key)) ERR_ALREADY_VOTED)
        
        (map-set votes vote-key {
            vote: support,
            voting-power: effective-power
        })
        
        (if support
            (map-set proposals proposal-id 
                (merge proposal {yes-votes: (+ (get yes-votes proposal) effective-power)})
            )
            (map-set proposals proposal-id 
                (merge proposal {no-votes: (+ (get no-votes proposal) effective-power)})
            )
        )
        (ok true)
    )
)

(define-public (execute-proposal (proposal-id uint))
    (let
        (
            (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
            (new-standard-id (+ (var-get standard-counter) u1))
        )
        (asserts! (> stacks-block-height (get voting-end proposal)) ERR_VOTING_ENDED)
        (asserts! (not (get executed proposal)) ERR_INVALID_PROPOSAL)
        (asserts! (>= (get yes-votes proposal) (var-get quorum-threshold)) ERR_INSUFFICIENT_VOTES)
        (asserts! (> (get yes-votes proposal) (get no-votes proposal)) ERR_INSUFFICIENT_VOTES)
        
        (map-set proposals proposal-id 
            (merge proposal {executed: true})
        )
        
        (map-set logistics-standards new-standard-id {
            title: (get title proposal),
            content: (get description proposal),
            standard-type: (get standard-type proposal),
            adopted-at: stacks-block-height,
            proposal-id: proposal-id
        })
        
        (var-set standard-counter new-standard-id)
        (ok new-standard-id)
    )
)

(define-public (update-voting-power (member principal) (new-power uint))
    (let
        (
            (member-info (unwrap! (map-get? members member) ERR_NOT_MEMBER))
        )
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
        (map-set members member 
            (merge member-info {voting-power: new-power})
        )
        (ok true)
    )
)

(define-public (set-voting-parameters (min-period uint) (quorum uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
        (var-set min-voting-period min-period)
        (var-set quorum-threshold quorum)
        (ok true)
    )
)

(define-read-only (get-member (member principal))
    (map-get? members member)
)

(define-read-only (get-proposal (proposal-id uint))
    (map-get? proposals proposal-id)
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
    (map-get? votes {proposal-id: proposal-id, voter: voter})
)

(define-read-only (get-standard (standard-id uint))
    (map-get? logistics-standards standard-id)
)

(define-read-only (get-proposal-count)
    (var-get proposal-counter)
)

(define-read-only (get-standard-count)
    (var-get standard-counter)
)

(define-read-only (get-voting-parameters)
    {
        min-voting-period: (var-get min-voting-period),
        quorum-threshold: (var-get quorum-threshold)
    }
)

(define-read-only (is-proposal-active (proposal-id uint))
    (match (map-get? proposals proposal-id)
        proposal (and 
            (<= stacks-block-height (get voting-end proposal))
            (not (get executed proposal))
        )
        false
    )
)

(define-read-only (get-proposal-results (proposal-id uint))
    (match (map-get? proposals proposal-id)
        proposal (some {
            total-votes: (+ (get yes-votes proposal) (get no-votes proposal)),
            yes-votes: (get yes-votes proposal),
            no-votes: (get no-votes proposal),
            passed: (and 
                (>= (get yes-votes proposal) (var-get quorum-threshold))
                (> (get yes-votes proposal) (get no-votes proposal))
            )
        })
        none
    )
)

(define-public (delegate-voting-power (delegate-to principal))
    (let
        (
            (sender tx-sender)
            (member-info (unwrap! (map-get? members sender) ERR_NOT_MEMBER))
        )
        (asserts! (not (is-eq sender delegate-to)) ERR_CANNOT_DELEGATE_TO_SELF)
        (asserts! (is-some (map-get? members delegate-to)) ERR_INVALID_DELEGATE)
        
        (map-set delegations sender {
            delegate-to: delegate-to,
            delegated-at: stacks-block-height
        })
        (ok true)
    )
)

(define-public (revoke-delegation)
    (let
        (
            (sender tx-sender)
        )
        (asserts! (is-some (map-get? delegations sender)) ERR_NOT_MEMBER)
        (map-delete delegations sender)
        (ok true)
    )
)

(define-read-only (get-delegation (member principal))
    (map-get? delegations member)
)

(define-read-only (get-effective-voting-power (member principal))
    (let
        (
            (member-info (unwrap! (map-get? members member) u0))
            (base-power (get voting-power member-info))
        )
        (match (map-get? delegations member)
            delegation u0
            base-power
        )
    )
)

(define-read-only (get-delegated-power (delegate principal))
    (fold sum-delegated-power (list 
        {member: CONTRACT_OWNER, power: u0}
    ) u0)
)

(define-private (sum-delegated-power (item {member: principal, power: uint}) (accumulator uint))
    (let
        (
            (member-delegation (map-get? delegations (get member item)))
        )
        (match member-delegation
            delegation-info
                (if (is-eq (get delegate-to delegation-info) (get member item))
                    (+ accumulator (get power item))
                    accumulator
                )
            accumulator
        )
    )
)
