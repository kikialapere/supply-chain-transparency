;; Product Registry Contract
;; Manages fundamental product information and registration system for supply chain transparency

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u401))
(define-constant ERR_NOT_FOUND (err u404))
(define-constant ERR_ALREADY_EXISTS (err u409))
(define-constant ERR_INVALID_INPUT (err u400))
(define-constant ERR_INSUFFICIENT_BALANCE (err u402))

;; Define product status constants
(define-constant STATUS_REGISTERED u1)
(define-constant STATUS_IN_PRODUCTION u2)
(define-constant STATUS_READY_TO_SHIP u3)
(define-constant STATUS_IN_TRANSIT u4)
(define-constant STATUS_DELIVERED u5)
(define-constant STATUS_RECALLED u6)

;; Data Variables
(define-data-var next-product-id uint u1)
(define-data-var next-batch-id uint u1)
(define-data-var registration-fee uint u1000000) ;; 1 STX in microSTX

;; Data Maps
;; Product information storage
(define-map products 
  { product-id: uint }
  {
    name: (string-utf8 100),
    category: (string-utf8 50),
    manufacturer: principal,
    created-at: uint,
    current-owner: principal,
    status: uint,
    metadata-hash: (buff 32),
    batch-id: (optional uint),
    is-active: bool
  }
)

;; Batch information for product groups
(define-map batches
  { batch-id: uint }
  {
    batch-name: (string-utf8 100),
    manufacturer: principal,
    created-at: uint,
    total-products: uint,
    metadata-hash: (buff 32)
  }
)

;; Product ownership history
(define-map ownership-history
  { product-id: uint, sequence: uint }
  {
    owner: principal,
    transferred-at: uint,
    transfer-reason: (string-utf8 100)
  }
)

;; Category management
(define-map categories
  { category-name: (string-utf8 50) }
  {
    description: (string-utf8 200),
    created-by: principal,
    is-active: bool
  }
)

;; Manufacturer permissions
(define-map authorized-manufacturers
  { manufacturer: principal }
  {
    company-name: (string-utf8 100),
    authorized-at: uint,
    authorized-by: principal,
    is-active: bool
  }
)

;; Product sequence numbers for ownership tracking
(define-map product-sequence-counters
  { product-id: uint }
  { next-sequence: uint }
)

;; Private Functions

;; Validate product name
(define-private (is-valid-product-name (name (string-utf8 100)))
  (and 
    (> (len name) u0)
    (<= (len name) u100)
  )
)

;; Validate category name
(define-private (is-valid-category (category (string-utf8 50)))
  (and 
    (> (len category) u0)
    (<= (len category) u50)
  )
)

;; Check if manufacturer is authorized
(define-private (is-authorized-manufacturer (manufacturer principal))
  (match (map-get? authorized-manufacturers { manufacturer: manufacturer })
    auth-info (get is-active auth-info)
    false
  )
)

;; Get next sequence number for ownership tracking
(define-private (get-next-sequence (product-id uint))
  (match (map-get? product-sequence-counters { product-id: product-id })
    counter (get next-sequence counter)
    u1
  )
)

;; Update sequence counter
(define-private (increment-sequence (product-id uint))
  (let ((current-seq (get-next-sequence product-id)))
    (map-set product-sequence-counters 
      { product-id: product-id }
      { next-sequence: (+ current-seq u1) }
    )
    current-seq
  )
)

;; Public Functions

;; Register a new product category
(define-public (register-category (category-name (string-utf8 50)) (description (string-utf8 200)))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (is-valid-category category-name) ERR_INVALID_INPUT)
    (asserts! (is-none (map-get? categories { category-name: category-name })) ERR_ALREADY_EXISTS)
    
    (map-set categories
      { category-name: category-name }
      {
        description: description,
        created-by: tx-sender,
        is-active: true
      }
    )
    (ok category-name)
  )
)

;; Authorize a manufacturer
(define-public (authorize-manufacturer (manufacturer principal) (company-name (string-utf8 100)))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (> (len company-name) u0) ERR_INVALID_INPUT)
    
    (map-set authorized-manufacturers
      { manufacturer: manufacturer }
      {
        company-name: company-name,
        authorized-at: stacks-block-height,
        authorized-by: tx-sender,
        is-active: true
      }
    )
    (ok manufacturer)
  )
)

;; Create a new batch
(define-public (create-batch (batch-name (string-utf8 100)) (metadata-hash (buff 32)))
  (let ((batch-id (var-get next-batch-id)))
    (asserts! (is-authorized-manufacturer tx-sender) ERR_UNAUTHORIZED)
    (asserts! (> (len batch-name) u0) ERR_INVALID_INPUT)
    
    (map-set batches
      { batch-id: batch-id }
      {
        batch-name: batch-name,
        manufacturer: tx-sender,
        created-at: stacks-block-height,
        total-products: u0,
        metadata-hash: metadata-hash
      }
    )
    
    (var-set next-batch-id (+ batch-id u1))
    (ok batch-id)
  )
)

;; Register a new product
(define-public (register-product 
  (name (string-utf8 100)) 
  (category (string-utf8 50)) 
  (metadata-hash (buff 32))
  (batch-id (optional uint))
)
  (let (
    (product-id (var-get next-product-id))
    (fee (var-get registration-fee))
  )
    ;; Validate inputs
    (asserts! (is-authorized-manufacturer tx-sender) ERR_UNAUTHORIZED)
    (asserts! (is-valid-product-name name) ERR_INVALID_INPUT)
    (asserts! (is-valid-category category) ERR_INVALID_INPUT)
    (asserts! (is-some (map-get? categories { category-name: category })) ERR_NOT_FOUND)
    
    ;; Validate batch if provided
    (match batch-id
      some-batch-id 
        (asserts! (is-some (map-get? batches { batch-id: some-batch-id })) ERR_NOT_FOUND)
      true
    )
    
    ;; Check payment
    (asserts! (>= (stx-get-balance tx-sender) fee) ERR_INSUFFICIENT_BALANCE)
    
    ;; Transfer registration fee to contract
    (try! (stx-transfer? fee tx-sender (as-contract tx-sender)))
    
    ;; Create product record
    (map-set products
      { product-id: product-id }
      {
        name: name,
        category: category,
        manufacturer: tx-sender,
        created-at: stacks-block-height,
        current-owner: tx-sender,
        status: STATUS_REGISTERED,
        metadata-hash: metadata-hash,
        batch-id: batch-id,
        is-active: true
      }
    )
    
    ;; Record initial ownership
    (map-set ownership-history
      { product-id: product-id, sequence: u1 }
      {
        owner: tx-sender,
        transferred-at: stacks-block-height,
        transfer-reason: u"Initial Registration"
      }
    )
    
    ;; Initialize sequence counter
    (map-set product-sequence-counters
      { product-id: product-id }
      { next-sequence: u2 }
    )
    
    ;; Update batch product count if batch is specified
    (match batch-id
      some-batch-id
        (match (map-get? batches { batch-id: some-batch-id })
          batch-info
            (map-set batches
              { batch-id: some-batch-id }
              (merge batch-info { total-products: (+ (get total-products batch-info) u1) })
            )
          false
        )
      true
    )
    
    ;; Increment product ID counter
    (var-set next-product-id (+ product-id u1))
    (ok product-id)
  )
)

;; Transfer product ownership
(define-public (transfer-ownership (product-id uint) (new-owner principal) (reason (string-utf8 100)))
  (match (map-get? products { product-id: product-id })
    product-info
      (begin
        (asserts! (is-eq tx-sender (get current-owner product-info)) ERR_UNAUTHORIZED)
        (asserts! (get is-active product-info) ERR_NOT_FOUND)
        (asserts! (> (len reason) u0) ERR_INVALID_INPUT)
        
        (let ((sequence (increment-sequence product-id)))
          ;; Update product ownership
          (map-set products
            { product-id: product-id }
            (merge product-info { current-owner: new-owner })
          )
          
          ;; Record ownership transfer
          (map-set ownership-history
            { product-id: product-id, sequence: sequence }
            {
              owner: new-owner,
            transferred-at: stacks-block-height,
              transfer-reason: reason
            }
          )
          
          (ok { product-id: product-id, new-owner: new-owner, sequence: sequence })
        )
      )
    ERR_NOT_FOUND
  )
)

;; Update product status
(define-public (update-product-status (product-id uint) (new-status uint))
  (match (map-get? products { product-id: product-id })
    product-info
      (begin
        (asserts! (is-eq tx-sender (get current-owner product-info)) ERR_UNAUTHORIZED)
        (asserts! (get is-active product-info) ERR_NOT_FOUND)
        (asserts! (and (>= new-status u1) (<= new-status u6)) ERR_INVALID_INPUT)
        
        (map-set products
          { product-id: product-id }
          (merge product-info { status: new-status })
        )
        
        (ok { product-id: product-id, status: new-status })
      )
    ERR_NOT_FOUND
  )
)

;; Deactivate a product (recall)
(define-public (deactivate-product (product-id uint) (reason (string-utf8 100)))
  (match (map-get? products { product-id: product-id })
    product-info
      (begin
        ;; Only manufacturer or contract owner can deactivate
        (asserts! (or 
          (is-eq tx-sender (get manufacturer product-info))
          (is-eq tx-sender CONTRACT_OWNER)
        ) ERR_UNAUTHORIZED)
        (asserts! (get is-active product-info) ERR_NOT_FOUND)
        
        (let ((sequence (increment-sequence product-id)))
          ;; Deactivate product and set status to recalled
          (map-set products
            { product-id: product-id }
            (merge product-info { 
              is-active: false,
              status: STATUS_RECALLED
            })
          )
          
          ;; Record deactivation in ownership history
          (map-set ownership-history
            { product-id: product-id, sequence: sequence }
            {
              owner: (get current-owner product-info),
              transferred-at: stacks-block-height,
              transfer-reason: reason
            }
          )
          
          (ok { product-id: product-id, deactivated: true })
        )
      )
    ERR_NOT_FOUND
  )
)

;; Read-only functions

;; Get product information
(define-read-only (get-product (product-id uint))
  (map-get? products { product-id: product-id })
)

;; Get batch information
(define-read-only (get-batch (batch-id uint))
  (map-get? batches { batch-id: batch-id })
)

;; Get ownership history entry
(define-read-only (get-ownership-history (product-id uint) (sequence uint))
  (map-get? ownership-history { product-id: product-id, sequence: sequence })
)

;; Get category information
(define-read-only (get-category (category-name (string-utf8 50)))
  (map-get? categories { category-name: category-name })
)

;; Get manufacturer authorization status
(define-read-only (get-manufacturer-info (manufacturer principal))
  (map-get? authorized-manufacturers { manufacturer: manufacturer })
)

;; Get current product ID counter
(define-read-only (get-next-product-id)
  (var-get next-product-id)
)

;; Get current batch ID counter
(define-read-only (get-next-batch-id)
  (var-get next-batch-id)
)

;; Get registration fee
(define-read-only (get-registration-fee)
  (var-get registration-fee)
)

;; Check if product exists and is active
(define-read-only (is-active-product (product-id uint))
  (match (map-get? products { product-id: product-id })
    product-info (get is-active product-info)
    false
  )
)

;; Get product owner
(define-read-only (get-product-owner (product-id uint))
  (match (map-get? products { product-id: product-id })
    product-info (some (get current-owner product-info))
    none
  )
)

;; Admin function to update registration fee
(define-public (set-registration-fee (new-fee uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (var-set registration-fee new-fee)
    (ok new-fee)
  )
)
