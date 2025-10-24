;; Custody Tracker Contract
;; Manages custody transfers, shipping conditions, and delivery confirmations

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-unauthorized (err u202))
(define-constant err-already-transferred (err u203))
(define-constant err-invalid-status (err u204))
(define-constant err-condition-violation (err u205))

;; Data Variables
(define-data-var transfer-counter uint u0)
(define-data-var alert-counter uint u0)

;; Data Maps
(define-map custody-transfers
  { transfer-id: uint }
  {
    product-id: uint,
    from-party: principal,
    to-party: principal,
    transfer-type: (string-ascii 32),
    location-from: (string-ascii 128),
    location-to: (string-ascii 128),
    initiated-at: uint,
    completed-at: uint,
    status: (string-ascii 16),
    payment-amount: uint,
    payment-released: bool
  }
)

(define-map shipping-conditions
  { transfer-id: uint, reading-id: uint }
  {
    temperature: int,
    humidity: uint,
    pressure: uint,
    recorded-by: principal,
    location: (string-ascii 128),
    timestamp: uint,
    within-limits: bool
  }
)

(define-map condition-alerts
  { alert-id: uint }
  {
    transfer-id: uint,
    alert-type: (string-ascii 32),
    severity: (string-ascii 16),
    description: (string-ascii 256),
    triggered-at: uint,
    acknowledged: bool,
    resolved: bool
  }
)

(define-map route-tracking
  { transfer-id: uint, checkpoint-id: uint }
  {
    location: (string-ascii 128),
    latitude: int,
    longitude: int,
    timestamp: uint,
    deviation-detected: bool,
    notes: (string-ascii 256)
  }
)

(define-map delivery-confirmations
  { transfer-id: uint }
  {
    confirmed-by: principal,
    confirmation-type: (string-ascii 32),
    signature-hash: (buff 32),
    condition-on-arrival: (string-ascii 64),
    confirmed-at: uint,
    damages-reported: bool
  }
)

(define-map authorized-handlers
  { handler: principal }
  {
    organization: (string-ascii 128),
    handler-type: (string-ascii 32),
    authorized-at: uint,
    active: bool
  }
)

;; Read-only functions
(define-read-only (get-transfer (transfer-id uint))
  (map-get? custody-transfers { transfer-id: transfer-id })
)

(define-read-only (get-shipping-condition (transfer-id uint) (reading-id uint))
  (map-get? shipping-conditions { transfer-id: transfer-id, reading-id: reading-id })
)

(define-read-only (get-alert (alert-id uint))
  (map-get? condition-alerts { alert-id: alert-id })
)

(define-read-only (get-route-checkpoint (transfer-id uint) (checkpoint-id uint))
  (map-get? route-tracking { transfer-id: transfer-id, checkpoint-id: checkpoint-id })
)

(define-read-only (get-delivery-confirmation (transfer-id uint))
  (map-get? delivery-confirmations { transfer-id: transfer-id })
)

(define-read-only (is-authorized-handler (handler principal))
  (match (map-get? authorized-handlers { handler: handler })
    auth-record (ok (get active auth-record))
    (ok false)
  )
)

(define-read-only (get-transfer-counter)
  (ok (var-get transfer-counter))
)

(define-read-only (get-alert-counter)
  (ok (var-get alert-counter))
)

;; Public functions
(define-public (authorize-handler (handler principal) (organization (string-ascii 128)) (handler-type (string-ascii 32)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-handlers
      { handler: handler }
      {
        organization: organization,
        handler-type: handler-type,
        authorized-at: burn-block-height,
        active: true
      }
    )
    (ok true)
  )
)

(define-public (revoke-handler-authorization (handler principal))
  (let
    (
      (auth-data (map-get? authorized-handlers { handler: handler }))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-some auth-data) err-not-found)
    (map-set authorized-handlers
      { handler: handler }
      (merge (unwrap-panic auth-data) { active: false })
    )
    (ok true)
  )
)

(define-public (initiate-transfer
  (product-id uint)
  (to-party principal)
  (transfer-type (string-ascii 32))
  (location-from (string-ascii 128))
  (location-to (string-ascii 128))
  (payment-amount uint)
)
  (let
    (
      (transfer-id (+ (var-get transfer-counter) u1))
    )
    (map-set custody-transfers
      { transfer-id: transfer-id }
      {
        product-id: product-id,
        from-party: tx-sender,
        to-party: to-party,
        transfer-type: transfer-type,
        location-from: location-from,
        location-to: location-to,
        initiated-at: burn-block-height,
        completed-at: u0,
        status: "in-transit",
        payment-amount: payment-amount,
        payment-released: false
      }
    )
    (var-set transfer-counter transfer-id)
    (ok transfer-id)
  )
)

(define-public (record-shipping-condition
  (transfer-id uint)
  (reading-id uint)
  (temperature int)
  (humidity uint)
  (pressure uint)
  (location (string-ascii 128))
  (within-limits bool)
)
  (begin
    (asserts! (is-some (map-get? custody-transfers { transfer-id: transfer-id })) err-not-found)
    (map-set shipping-conditions
      { transfer-id: transfer-id, reading-id: reading-id }
      {
        temperature: temperature,
        humidity: humidity,
        pressure: pressure,
        recorded-by: tx-sender,
        location: location,
        timestamp: burn-block-height,
        within-limits: within-limits
      }
    )
    (ok true)
  )
)

(define-public (trigger-alert
  (transfer-id uint)
  (alert-type (string-ascii 32))
  (severity (string-ascii 16))
  (description (string-ascii 256))
)
  (let
    (
      (alert-id (+ (var-get alert-counter) u1))
    )
    (asserts! (is-some (map-get? custody-transfers { transfer-id: transfer-id })) err-not-found)
    (map-set condition-alerts
      { alert-id: alert-id }
      {
        transfer-id: transfer-id,
        alert-type: alert-type,
        severity: severity,
        description: description,
        triggered-at: burn-block-height,
        acknowledged: false,
        resolved: false
      }
    )
    (var-set alert-counter alert-id)
    (ok alert-id)
  )
)

(define-public (acknowledge-alert (alert-id uint))
  (let
    (
      (alert-data (map-get? condition-alerts { alert-id: alert-id }))
    )
    (asserts! (is-some alert-data) err-not-found)
    (map-set condition-alerts
      { alert-id: alert-id }
      (merge (unwrap-panic alert-data) { acknowledged: true })
    )
    (ok true)
  )
)

(define-public (resolve-alert (alert-id uint))
  (let
    (
      (alert-data (map-get? condition-alerts { alert-id: alert-id }))
    )
    (asserts! (is-some alert-data) err-not-found)
    (map-set condition-alerts
      { alert-id: alert-id }
      (merge (unwrap-panic alert-data) { resolved: true })
    )
    (ok true)
  )
)

(define-public (add-route-checkpoint
  (transfer-id uint)
  (checkpoint-id uint)
  (location (string-ascii 128))
  (latitude int)
  (longitude int)
  (deviation-detected bool)
  (notes (string-ascii 256))
)
  (begin
    (asserts! (is-some (map-get? custody-transfers { transfer-id: transfer-id })) err-not-found)
    (map-set route-tracking
      { transfer-id: transfer-id, checkpoint-id: checkpoint-id }
      {
        location: location,
        latitude: latitude,
        longitude: longitude,
        timestamp: burn-block-height,
        deviation-detected: deviation-detected,
        notes: notes
      }
    )
    (ok true)
  )
)

(define-public (confirm-delivery
  (transfer-id uint)
  (confirmation-type (string-ascii 32))
  (signature-hash (buff 32))
  (condition-on-arrival (string-ascii 64))
  (damages-reported bool)
)
  (let
    (
      (transfer-data (map-get? custody-transfers { transfer-id: transfer-id }))
    )
    (asserts! (is-some transfer-data) err-not-found)
    (asserts! (is-eq (get to-party (unwrap-panic transfer-data)) tx-sender) err-unauthorized)
    (map-set delivery-confirmations
      { transfer-id: transfer-id }
      {
        confirmed-by: tx-sender,
        confirmation-type: confirmation-type,
        signature-hash: signature-hash,
        condition-on-arrival: condition-on-arrival,
        confirmed-at: burn-block-height,
        damages-reported: damages-reported
      }
    )
    (map-set custody-transfers
      { transfer-id: transfer-id }
      (merge (unwrap-panic transfer-data) { status: "delivered", completed-at: burn-block-height })
    )
    (ok true)
  )
)

(define-public (release-payment (transfer-id uint))
  (let
    (
      (transfer-data (map-get? custody-transfers { transfer-id: transfer-id }))
    )
    (asserts! (is-some transfer-data) err-not-found)
    (asserts! (is-some (map-get? delivery-confirmations { transfer-id: transfer-id })) err-not-found)
    (asserts! (is-eq (get status (unwrap-panic transfer-data)) "delivered") err-invalid-status)
    (asserts! (not (get payment-released (unwrap-panic transfer-data))) err-already-transferred)
    (map-set custody-transfers
      { transfer-id: transfer-id }
      (merge (unwrap-panic transfer-data) { payment-released: true })
    )
    (ok true)
  )
)

(define-public (update-transfer-status (transfer-id uint) (new-status (string-ascii 16)))
  (let
    (
      (transfer-data (map-get? custody-transfers { transfer-id: transfer-id }))
    )
    (asserts! (is-some transfer-data) err-not-found)
    (map-set custody-transfers
      { transfer-id: transfer-id }
      (merge (unwrap-panic transfer-data) { status: new-status })
    )
    (ok true)
  )
)

(define-public (cancel-transfer (transfer-id uint))
  (let
    (
      (transfer-data (map-get? custody-transfers { transfer-id: transfer-id }))
    )
    (asserts! (is-some transfer-data) err-not-found)
    (asserts! (is-eq (get from-party (unwrap-panic transfer-data)) tx-sender) err-unauthorized)
    (asserts! (is-eq (get status (unwrap-panic transfer-data)) "in-transit") err-invalid-status)
    (map-set custody-transfers
      { transfer-id: transfer-id }
      (merge (unwrap-panic transfer-data) { status: "cancelled", completed-at: burn-block-height })
    )
    (ok true)
  )
)

;; title: custody-tracker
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

