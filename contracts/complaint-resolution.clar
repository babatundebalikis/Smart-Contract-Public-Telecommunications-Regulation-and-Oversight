;; Consumer Complaint Resolution Contract
;; Handles disputes between customers and telecommunications companies

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u400))
(define-constant ERR-COMPLAINT-NOT-FOUND (err u401))
(define-constant ERR-INVALID-STATUS (err u402))
(define-constant ERR-INVALID-PRIORITY (err u403))
(define-constant ERR-RESOLUTION-EXISTS (err u404))

;; Data Variables
(define-data-var next-complaint-id uint u1)
(define-data-var next-resolution-id uint u1)

;; Data Maps
(define-map complaints
  { complaint-id: uint }
  {
    customer-id: principal,
    provider-id: uint,
    complaint-type: uint,
    priority: uint,
    description: (string-ascii 500),
    filed-at: uint,
    status: uint,
    assigned-to: (optional principal)
  }
)

(define-map complaint-resolutions
  { resolution-id: uint }
  {
    complaint-id: uint,
    resolution-type: uint,
    resolution-details: (string-ascii 500),
    compensation-amount: uint,
    resolved-by: principal,
    resolved-at: uint,
    customer-satisfaction: (optional uint)
  }
)

(define-map provider-complaints
  { provider-id: uint }
  {
    total-complaints: uint,
    resolved-complaints: uint,
    average-resolution-time: uint,
    satisfaction-score: uint,
    last-updated: uint
  }
)

(define-map customer-history
  { customer-id: principal }
  {
    total-complaints: uint,
    resolved-complaints: uint,
    total-compensation: uint,
    last-complaint: uint
  }
)

;; Complaint types
(define-constant COMPLAINT-BILLING u1)
(define-constant COMPLAINT-SERVICE-QUALITY u2)
(define-constant COMPLAINT-OUTAGE u3)
(define-constant COMPLAINT-CUSTOMER-SERVICE u4)
(define-constant COMPLAINT-PRIVACY u5)

;; Priority levels
(define-constant PRIORITY-LOW u1)
(define-constant PRIORITY-MEDIUM u2)
(define-constant PRIORITY-HIGH u3)
(define-constant PRIORITY-URGENT u4)

;; Complaint status
(define-constant STATUS-FILED u1)
(define-constant STATUS-UNDER-REVIEW u2)
(define-constant STATUS-INVESTIGATING u3)
(define-constant STATUS-RESOLVED u4)
(define-constant STATUS-CLOSED u5)

;; Resolution types
(define-constant RESOLUTION-REFUND u1)
(define-constant RESOLUTION-SERVICE-CREDIT u2)
(define-constant RESOLUTION-POLICY-CHANGE u3)
(define-constant RESOLUTION-NO-ACTION u4)

;; Public Functions

;; File a complaint
(define-public (file-complaint
  (provider-id uint)
  (complaint-type uint)
  (priority uint)
  (description (string-ascii 500)))
  (let ((complaint-id (var-get next-complaint-id)))
    (asserts! (<= complaint-type COMPLAINT-PRIVACY) ERR-INVALID-STATUS)
    (asserts! (<= priority PRIORITY-URGENT) ERR-INVALID-PRIORITY)

    (map-set complaints
      { complaint-id: complaint-id }
      {
        customer-id: tx-sender,
        provider-id: provider-id,
        complaint-type: complaint-type,
        priority: priority,
        description: description,
        filed-at: block-height,
        status: STATUS-FILED,
        assigned-to: none
      }
    )

    (var-set next-complaint-id (+ complaint-id u1))
    (update-provider-complaint-stats provider-id)
    (update-customer-history tx-sender)
    (ok complaint-id)
  )
)

;; Assign complaint to investigator
(define-public (assign-complaint (complaint-id uint) (investigator principal))
  (let ((complaint (unwrap! (map-get? complaints { complaint-id: complaint-id }) ERR-COMPLAINT-NOT-FOUND)))
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)

    (map-set complaints
      { complaint-id: complaint-id }
      (merge complaint {
        assigned-to: (some investigator),
        status: STATUS-UNDER-REVIEW
      })
    )
    (ok true)
  )
)

;; Update complaint status
(define-public (update-complaint-status (complaint-id uint) (new-status uint))
  (let ((complaint (unwrap! (map-get? complaints { complaint-id: complaint-id }) ERR-COMPLAINT-NOT-FOUND)))
    (asserts! (or (is-eq tx-sender CONTRACT-OWNER)
                  (is-eq (some tx-sender) (get assigned-to complaint))) ERR-NOT-AUTHORIZED)
    (asserts! (<= new-status STATUS-CLOSED) ERR-INVALID-STATUS)

    (map-set complaints
      { complaint-id: complaint-id }
      (merge complaint { status: new-status })
    )
    (ok true)
  )
)

;; Resolve complaint
(define-public (resolve-complaint
  (complaint-id uint)
  (resolution-type uint)
  (resolution-details (string-ascii 500))
  (compensation-amount uint))
  (let (
    (resolution-id (var-get next-resolution-id))
    (complaint (unwrap! (map-get? complaints { complaint-id: complaint-id }) ERR-COMPLAINT-NOT-FOUND))
  )
    (asserts! (or (is-eq tx-sender CONTRACT-OWNER)
                  (is-eq (some tx-sender) (get assigned-to complaint))) ERR-NOT-AUTHORIZED)
    (asserts! (is-none (map-get? complaint-resolutions { resolution-id: resolution-id })) ERR-RESOLUTION-EXISTS)

    (map-set complaint-resolutions
      { resolution-id: resolution-id }
      {
        complaint-id: complaint-id,
        resolution-type: resolution-type,
        resolution-details: resolution-details,
        compensation-amount: compensation-amount,
        resolved-by: tx-sender,
        resolved-at: block-height,
        customer-satisfaction: none
      }
    )

    ;; Update complaint status to resolved
    (map-set complaints
      { complaint-id: complaint-id }
      (merge complaint { status: STATUS-RESOLVED })
    )

    (var-set next-resolution-id (+ resolution-id u1))
    (update-resolution-stats (get provider-id complaint) (get filed-at complaint))
    (ok resolution-id)
  )
)

;; Submit customer satisfaction rating
(define-public (rate-resolution (resolution-id uint) (satisfaction-score uint))
  (let ((resolution (unwrap! (map-get? complaint-resolutions { resolution-id: resolution-id }) ERR-COMPLAINT-NOT-FOUND)))
    (asserts! (<= satisfaction-score u10) ERR-INVALID-STATUS)

    (map-set complaint-resolutions
      { resolution-id: resolution-id }
      (merge resolution { customer-satisfaction: (some satisfaction-score) })
    )
    (ok true)
  )
)

;; Private Functions

;; Update provider complaint statistics
(define-private (update-provider-complaint-stats (provider-id uint))
  (let ((current-stats (default-to
    {
      total-complaints: u0,
      resolved-complaints: u0,
      average-resolution-time: u0,
      satisfaction-score: u0,
      last-updated: u0
    }
    (map-get? provider-complaints { provider-id: provider-id })
  )))
    (map-set provider-complaints
      { provider-id: provider-id }
      (merge current-stats {
        total-complaints: (+ (get total-complaints current-stats) u1),
        last-updated: block-height
      })
    )
    true
  )
)

;; Update customer complaint history
(define-private (update-customer-history (customer-id principal))
  (let ((current-history (default-to
    {
      total-complaints: u0,
      resolved-complaints: u0,
      total-compensation: u0,
      last-complaint: u0
    }
    (map-get? customer-history { customer-id: customer-id })
  )))
    (map-set customer-history
      { customer-id: customer-id }
      (merge current-history {
        total-complaints: (+ (get total-complaints current-history) u1),
        last-complaint: block-height
      })
    )
    true
  )
)

;; Update resolution statistics
(define-private (update-resolution-stats (provider-id uint) (filed-at uint))
  (let (
    (current-stats (default-to
      {
        total-complaints: u0,
        resolved-complaints: u0,
        average-resolution-time: u0,
        satisfaction-score: u0,
        last-updated: u0
      }
      (map-get? provider-complaints { provider-id: provider-id })
    ))
    (resolution-time (- block-height filed-at))
    (resolved-count (+ (get resolved-complaints current-stats) u1))
    (new-avg-time (/ (+ (* (get average-resolution-time current-stats) (get resolved-complaints current-stats)) resolution-time) resolved-count))
  )
    (map-set provider-complaints
      { provider-id: provider-id }
      (merge current-stats {
        resolved-complaints: resolved-count,
        average-resolution-time: new-avg-time,
        last-updated: block-height
      })
    )
    true
  )
)

;; Read-only Functions

;; Get complaint details
(define-read-only (get-complaint (complaint-id uint))
  (map-get? complaints { complaint-id: complaint-id })
)

;; Get resolution details
(define-read-only (get-resolution (resolution-id uint))
  (map-get? complaint-resolutions { resolution-id: resolution-id })
)

;; Get provider complaint statistics
(define-read-only (get-provider-stats (provider-id uint))
  (map-get? provider-complaints { provider-id: provider-id })
)

;; Get customer complaint history
(define-read-only (get-customer-history (customer-id principal))
  (map-get? customer-history { customer-id: customer-id })
)

;; Check if complaint is resolved
(define-read-only (is-complaint-resolved (complaint-id uint))
  (let ((complaint (map-get? complaints { complaint-id: complaint-id })))
    (match complaint
      some-complaint
        (or (is-eq (get status some-complaint) STATUS-RESOLVED)
            (is-eq (get status some-complaint) STATUS-CLOSED))
      false
    )
  )
)

;; Get contract owner
(define-read-only (get-contract-owner)
  CONTRACT-OWNER
)
