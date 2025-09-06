;; Supply Chain Contract
;; Handles complex supply chain operations and event tracking for product provenance

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u401))
(define-constant ERR_NOT_FOUND (err u404))
(define-constant ERR_ALREADY_EXISTS (err u409))
(define-constant ERR_INVALID_INPUT (err u400))
(define-constant ERR_INVALID_STATUS_TRANSITION (err u403))
(define-constant ERR_INSUFFICIENT_BALANCE (err u402))

;; Event type constants
(define-constant EVENT_MANUFACTURED u1)
(define-constant EVENT_QUALITY_CHECK u2)
(define-constant EVENT_SHIPPED u3)
(define-constant EVENT_IN_TRANSIT u4)
(define-constant EVENT_DELIVERED u5)
(define-constant EVENT_RETURNED u6)
(define-constant EVENT_RECALLED u7)
(define-constant EVENT_DISPOSED u8)

;; Stakeholder role constants
(define-constant ROLE_MANUFACTURER u1)
(define-constant ROLE_SUPPLIER u2)
(define-constant ROLE_DISTRIBUTOR u3)
(define-constant ROLE_RETAILER u4)
(define-constant ROLE_CONSUMER u5)
(define-constant ROLE_INSPECTOR u6)
(define-constant ROLE_LOGISTICS u7)

;; Data Variables
(define-data-var next-event-id uint u1)
(define-data-var next-location-id uint u1)
(define-data-var verification-fee uint u100000) ;; 0.1 STX in microSTX
(define-data-var compliance-threshold uint u75) ;; 75% compliance score required

;; Data Maps

;; Supply chain events tracking
(define-map supply-chain-events
  { event-id: uint }
  {
    product-id: uint,
    event-type: uint,
    location: (string-utf8 100),
    timestamp: uint,
    actor: principal,
    verified: bool,
    data-hash: (buff 32),
    description: (string-utf8 200),
    environmental-impact: (optional uint),
    quality-score: (optional uint)
  }
)

;; Location registry for supply chain tracking
(define-map locations
  { location-id: uint }
  {
    name: (string-utf8 100),
    address: (string-utf8 200),
    coordinates: (optional (string-utf8 50)),
    facility-type: (string-utf8 50),
    registered-by: principal,
    is-verified: bool
  }
)

;; Stakeholder permissions and roles
(define-map stakeholders
  { stakeholder: principal }
  {
    role: uint,
    company-name: (string-utf8 100),
    authorized-by: principal,
    authorized-at: uint,
    compliance-score: uint,
    is-active: bool
  }
)

;; Product journey tracking - maps product to ordered list of events
(define-map product-journey
  { product-id: uint, event-sequence: uint }
  {
    event-id: uint,
    previous-event: (optional uint),
    next-event: (optional uint)
  }
)

;; Product journey metadata
(define-map product-journey-meta
  { product-id: uint }
  {
    first-event: (optional uint),
    last-event: (optional uint),
    total-events: uint,
    current-location: (optional (string-utf8 100)),
    journey-started: uint
  }
)

;; Quality checkpoints and certifications
(define-map quality-checkpoints
  { checkpoint-id: uint }
  {
    product-id: uint,
    inspector: principal,
    checkpoint-type: (string-utf8 50),
    passed: bool,
    score: uint,
    timestamp: uint,
    notes: (string-utf8 300),
    certification-hash: (buff 32)
  }
)

;; Compliance tracking for regulatory requirements
(define-map compliance-records
  { record-id: uint }
  {
    product-id: uint,
    regulation-type: (string-utf8 100),
    compliance-status: bool,
    verified-by: principal,
    verification-date: uint,
    expiry-date: (optional uint),
    documentation-hash: (buff 32)
  }
)

;; Event sequence counters
(define-map event-sequence-counters
  { product-id: uint }
  { next-sequence: uint }
)

;; Verification requests
(define-map verification-requests
  { request-id: uint }
  {
    product-id: uint,
    requester: principal,
    verification-type: (string-utf8 50),
    status: (string-utf8 20),
    requested-at: uint,
    verified-by: (optional principal),
    verified-at: (optional uint)
  }
)

;; Private Functions

;; Validate event type
(define-private (is-valid-event-type (event-type uint))
  (and (>= event-type u1) (<= event-type u8))
)

;; Validate stakeholder role
(define-private (is-valid-role (role uint))
  (and (>= role u1) (<= role u7))
)

;; Check if stakeholder is authorized
(define-private (is-authorized-stakeholder (stakeholder principal))
  (match (map-get? stakeholders { stakeholder: stakeholder })
    stakeholder-info (get is-active stakeholder-info)
    false
  )
)

;; Check if stakeholder has specific role
(define-private (has-role (stakeholder principal) (required-role uint))
  (match (map-get? stakeholders { stakeholder: stakeholder })
    stakeholder-info 
      (and 
        (get is-active stakeholder-info)
        (is-eq (get role stakeholder-info) required-role)
      )
    false
  )
)

;; Get next event sequence for a product
(define-private (get-next-event-sequence (product-id uint))
  (match (map-get? event-sequence-counters { product-id: product-id })
    counter (get next-sequence counter)
    u1
  )
)

;; Increment event sequence counter
(define-private (increment-event-sequence (product-id uint))
  (let ((current-seq (get-next-event-sequence product-id)))
    (map-set event-sequence-counters
      { product-id: product-id }
      { next-sequence: (+ current-seq u1) }
    )
    current-seq
  )
)

;; Validate compliance score
(define-private (is-compliant-score (score uint))
  (>= score (var-get compliance-threshold))
)

;; Public Functions

;; Register a new stakeholder
(define-public (register-stakeholder 
  (stakeholder principal) 
  (role uint) 
  (company-name (string-utf8 100))
)
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (is-valid-role role) ERR_INVALID_INPUT)
    (asserts! (> (len company-name) u0) ERR_INVALID_INPUT)
    (asserts! (is-none (map-get? stakeholders { stakeholder: stakeholder })) ERR_ALREADY_EXISTS)
    
    (map-set stakeholders
      { stakeholder: stakeholder }
      {
        role: role,
        company-name: company-name,
        authorized-by: tx-sender,
        authorized-at: stacks-block-height,
        compliance-score: u100,
        is-active: true
      }
    )
    (ok stakeholder)
  )
)

;; Register a new location
(define-public (register-location 
  (name (string-utf8 100)) 
  (address (string-utf8 200)) 
  (coordinates (optional (string-utf8 50))) 
  (facility-type (string-utf8 50))
)
  (let ((location-id (var-get next-location-id)))
    (asserts! (is-authorized-stakeholder tx-sender) ERR_UNAUTHORIZED)
    (asserts! (> (len name) u0) ERR_INVALID_INPUT)
    (asserts! (> (len address) u0) ERR_INVALID_INPUT)
    
    (map-set locations
      { location-id: location-id }
      {
        name: name,
        address: address,
        coordinates: coordinates,
        facility-type: facility-type,
        registered-by: tx-sender,
        is-verified: false
      }
    )
    
    (var-set next-location-id (+ location-id u1))
    (ok location-id)
  )
)

;; Record a supply chain event
(define-public (record-event 
  (product-id uint) 
  (event-type uint) 
  (location (string-utf8 100)) 
  (description (string-utf8 200)) 
  (data-hash (buff 32))
  (environmental-impact (optional uint))
  (quality-score (optional uint))
)
  (let (
    (event-id (var-get next-event-id))
    (sequence (increment-event-sequence product-id))
  )
    (asserts! (is-authorized-stakeholder tx-sender) ERR_UNAUTHORIZED)
    (asserts! (is-valid-event-type event-type) ERR_INVALID_INPUT)
    (asserts! (> (len location) u0) ERR_INVALID_INPUT)
    (asserts! (> (len description) u0) ERR_INVALID_INPUT)
    
    ;; Validate quality score if provided
    (match quality-score
      score (asserts! (<= score u100) ERR_INVALID_INPUT)
      true
    )
    
    ;; Record the event
    (map-set supply-chain-events
      { event-id: event-id }
      {
        product-id: product-id,
        event-type: event-type,
        location: location,
        timestamp: stacks-block-height,
        actor: tx-sender,
        verified: false,
        data-hash: data-hash,
        description: description,
        environmental-impact: environmental-impact,
        quality-score: quality-score
      }
    )
    
    ;; Update product journey
    (match (map-get? product-journey-meta { product-id: product-id })
      journey-meta
        (begin
          ;; Link to previous event if exists
          (match (get last-event journey-meta)
            last-event-id
              (map-set product-journey
                { product-id: product-id, event-sequence: (- sequence u1) }
                (merge 
                  (unwrap-panic (map-get? product-journey { product-id: product-id, event-sequence: (- sequence u1) }))
                  { next-event: (some event-id) }
                )
              )
            false
          )
          
          ;; Add current event to journey
          (map-set product-journey
            { product-id: product-id, event-sequence: sequence }
            {
              event-id: event-id,
              previous-event: (get last-event journey-meta),
              next-event: none
            }
          )
          
          ;; Update journey metadata
          (map-set product-journey-meta
            { product-id: product-id }
            (merge journey-meta {
              last-event: (some event-id),
              total-events: (+ (get total-events journey-meta) u1),
              current-location: (some location)
            })
          )
        )
      ;; First event for this product
      (begin
        (map-set product-journey
          { product-id: product-id, event-sequence: sequence }
          {
            event-id: event-id,
            previous-event: none,
            next-event: none
          }
        )
        
        (map-set product-journey-meta
          { product-id: product-id }
          {
            first-event: (some event-id),
            last-event: (some event-id),
            total-events: u1,
            current-location: (some location),
            journey-started: stacks-block-height
          }
        )
      )
    )
    
    (var-set next-event-id (+ event-id u1))
    (ok event-id)
  )
)

;; Verify a supply chain event
(define-public (verify-event (event-id uint))
  (match (map-get? supply-chain-events { event-id: event-id })
    event-info
      (begin
        (asserts! (has-role tx-sender ROLE_INSPECTOR) ERR_UNAUTHORIZED)
        (asserts! (not (get verified event-info)) ERR_ALREADY_EXISTS)
        
        ;; Charge verification fee
        (let ((fee (var-get verification-fee)))
          (asserts! (>= (stx-get-balance tx-sender) fee) ERR_INSUFFICIENT_BALANCE)
          (try! (stx-transfer? fee tx-sender (as-contract tx-sender)))
        )
        
        ;; Mark event as verified
        (map-set supply-chain-events
          { event-id: event-id }
          (merge event-info { verified: true })
        )
        
        (ok { event-id: event-id, verified: true })
      )
    ERR_NOT_FOUND
  )
)

;; Record quality checkpoint
(define-public (record-quality-checkpoint 
  (product-id uint) 
  (checkpoint-type (string-utf8 50)) 
  (passed bool) 
  (score uint) 
  (notes (string-utf8 300)) 
  (certification-hash (buff 32))
)
  (let ((checkpoint-id (var-get next-event-id))) ;; Reuse event ID counter
    (asserts! (has-role tx-sender ROLE_INSPECTOR) ERR_UNAUTHORIZED)
    (asserts! (<= score u100) ERR_INVALID_INPUT)
    (asserts! (> (len checkpoint-type) u0) ERR_INVALID_INPUT)
    
    (map-set quality-checkpoints
      { checkpoint-id: checkpoint-id }
      {
        product-id: product-id,
        inspector: tx-sender,
        checkpoint-type: checkpoint-type,
        passed: passed,
        score: score,
        timestamp: stacks-block-height,
        notes: notes,
        certification-hash: certification-hash
      }
    )
    
    (var-set next-event-id (+ checkpoint-id u1))
    (ok checkpoint-id)
  )
)

;; Record compliance verification
(define-public (record-compliance 
  (product-id uint) 
  (regulation-type (string-utf8 100)) 
  (compliance-status bool) 
  (expiry-date (optional uint)) 
  (documentation-hash (buff 32))
)
  (let ((record-id (var-get next-event-id))) ;; Reuse event ID counter
    (asserts! (has-role tx-sender ROLE_INSPECTOR) ERR_UNAUTHORIZED)
    (asserts! (> (len regulation-type) u0) ERR_INVALID_INPUT)
    
    (map-set compliance-records
      { record-id: record-id }
      {
        product-id: product-id,
        regulation-type: regulation-type,
        compliance-status: compliance-status,
        verified-by: tx-sender,
        verification-date: stacks-block-height,
        expiry-date: expiry-date,
        documentation-hash: documentation-hash
      }
    )
    
    (var-set next-event-id (+ record-id u1))
    (ok record-id)
  )
)

;; Update stakeholder compliance score
(define-public (update-compliance-score (stakeholder principal) (new-score uint))
  (match (map-get? stakeholders { stakeholder: stakeholder })
    stakeholder-info
      (begin
        (asserts! (has-role tx-sender ROLE_INSPECTOR) ERR_UNAUTHORIZED)
        (asserts! (<= new-score u100) ERR_INVALID_INPUT)
        
        (map-set stakeholders
          { stakeholder: stakeholder }
          (merge stakeholder-info { compliance-score: new-score })
        )
        
        (ok { stakeholder: stakeholder, score: new-score })
      )
    ERR_NOT_FOUND
  )
)

;; Deactivate stakeholder
(define-public (deactivate-stakeholder (stakeholder principal) (reason (string-utf8 200)))
  (match (map-get? stakeholders { stakeholder: stakeholder })
    stakeholder-info
      (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (get is-active stakeholder-info) ERR_NOT_FOUND)
        (asserts! (> (len reason) u0) ERR_INVALID_INPUT)
        
        (map-set stakeholders
          { stakeholder: stakeholder }
          (merge stakeholder-info { is-active: false })
        )
        
        (ok { stakeholder: stakeholder, deactivated: true })
      )
    ERR_NOT_FOUND
  )
)

;; Read-only Functions

;; Get supply chain event
(define-read-only (get-event (event-id uint))
  (map-get? supply-chain-events { event-id: event-id })
)

;; Get location information
(define-read-only (get-location (location-id uint))
  (map-get? locations { location-id: location-id })
)

;; Get stakeholder information
(define-read-only (get-stakeholder (stakeholder principal))
  (map-get? stakeholders { stakeholder: stakeholder })
)

;; Get product journey metadata
(define-read-only (get-product-journey-meta (product-id uint))
  (map-get? product-journey-meta { product-id: product-id })
)

;; Get specific journey event
(define-read-only (get-journey-event (product-id uint) (sequence uint))
  (map-get? product-journey { product-id: product-id, event-sequence: sequence })
)

;; Get quality checkpoint
(define-read-only (get-quality-checkpoint (checkpoint-id uint))
  (map-get? quality-checkpoints { checkpoint-id: checkpoint-id })
)

;; Get compliance record
(define-read-only (get-compliance-record (record-id uint))
  (map-get? compliance-records { record-id: record-id })
)

;; Check if stakeholder is compliant
(define-read-only (is-stakeholder-compliant (stakeholder principal))
  (match (map-get? stakeholders { stakeholder: stakeholder })
    stakeholder-info (is-compliant-score (get compliance-score stakeholder-info))
    false
  )
)

;; Get current verification fee
(define-read-only (get-verification-fee)
  (var-get verification-fee)
)

;; Get compliance threshold
(define-read-only (get-compliance-threshold)
  (var-get compliance-threshold)
)

;; Get next event ID
(define-read-only (get-next-event-id)
  (var-get next-event-id)
)

;; Admin functions
(define-public (set-verification-fee (new-fee uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (var-set verification-fee new-fee)
    (ok new-fee)
  )
)

(define-public (set-compliance-threshold (new-threshold uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (<= new-threshold u100) ERR_INVALID_INPUT)
    (var-set compliance-threshold new-threshold)
    (ok new-threshold)
  )
)
