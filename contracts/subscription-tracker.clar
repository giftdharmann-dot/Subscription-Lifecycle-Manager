;; Subscription Tracker Contract
;; Service discovery, billing detection, renewal alerts, and contract storage

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-input (err u104))

;; Data Variables
(define-data-var subscription-counter uint u0)
(define-data-var total-subscriptions uint u0)

;; Subscription Data Map
(define-map subscriptions
  { subscription-id: uint }
  {
    owner: principal,
    service-name: (string-ascii 50),
    service-category: (string-ascii 30),
    billing-amount: uint,
    billing-cycle: (string-ascii 20),
    start-date: uint,
    next-billing-date: uint,
    auto-renewal: bool,
    payment-method: (string-ascii 30),
    status: (string-ascii 20),
    contract-terms: (string-utf8 500),
    created-at: uint,
    updated-at: uint
  }
)

;; User Subscriptions Index
(define-map user-subscription-ids
  { owner: principal, index: uint }
  { subscription-id: uint }
)

(define-map user-subscription-count
  { owner: principal }
  { count: uint }
)

;; Renewal Alert Settings
(define-map renewal-alerts
  { subscription-id: uint }
  {
    enabled: bool,
    alert-days-before: uint,
    last-alert-sent: uint,
    alert-email: (string-ascii 100)
  }
)

;; Service Discovery Registry
(define-map service-registry
  { service-name: (string-ascii 50) }
  {
    category: (string-ascii 30),
    average-cost: uint,
    provider: (string-ascii 100),
    description: (string-utf8 200),
    registered-by: principal,
    registered-at: uint
  }
)

;; Read-only functions

(define-read-only (get-subscription (subscription-id uint))
  (ok (map-get? subscriptions { subscription-id: subscription-id }))
)

(define-read-only (get-subscription-count (user principal))
  (default-to 
    { count: u0 }
    (map-get? user-subscription-count { owner: user })
  )
)

(define-read-only (get-user-subscription-at-index (user principal) (index uint))
  (ok (map-get? user-subscription-ids { owner: user, index: index }))
)

(define-read-only (get-renewal-alert-settings (subscription-id uint))
  (ok (map-get? renewal-alerts { subscription-id: subscription-id }))
)

(define-read-only (get-service-info (service-name (string-ascii 50)))
  (ok (map-get? service-registry { service-name: service-name }))
)

(define-read-only (get-total-subscriptions)
  (ok (var-get total-subscriptions))
)

(define-read-only (is-subscription-active (subscription-id uint))
  (match (map-get? subscriptions { subscription-id: subscription-id })
    subscription (ok (is-eq (get status subscription) "active"))
    (err err-not-found)
  )
)

;; Public functions

;; Register a new subscription
(define-public (register-subscription 
  (service-name (string-ascii 50))
  (service-category (string-ascii 30))
  (billing-amount uint)
  (billing-cycle (string-ascii 20))
  (start-date uint)
  (next-billing-date uint)
  (auto-renewal bool)
  (payment-method (string-ascii 30))
  (contract-terms (string-utf8 500))
)
  (let
    (
      (new-id (+ (var-get subscription-counter) u1))
      (user tx-sender)
      (current-count (get count (get-subscription-count user)))
    )
    (asserts! (> billing-amount u0) err-invalid-input)
    (asserts! (>= next-billing-date start-date) err-invalid-input)
    
    ;; Create subscription entry
    (map-set subscriptions
      { subscription-id: new-id }
      {
        owner: user,
        service-name: service-name,
        service-category: service-category,
        billing-amount: billing-amount,
        billing-cycle: billing-cycle,
        start-date: start-date,
        next-billing-date: next-billing-date,
        auto-renewal: auto-renewal,
        payment-method: payment-method,
        status: "active",
        contract-terms: contract-terms,
        created-at: stacks-block-height,
        updated-at: stacks-block-height
      }
    )
    
    ;; Update user subscription index
    (map-set user-subscription-ids
      { owner: user, index: current-count }
      { subscription-id: new-id }
    )
    
    ;; Update counters
    (map-set user-subscription-count
      { owner: user }
      { count: (+ current-count u1) }
    )
    
    (var-set subscription-counter new-id)
    (var-set total-subscriptions (+ (var-get total-subscriptions) u1))
    
    (ok new-id)
  )
)

;; Update billing information
(define-public (update-billing-info
  (subscription-id uint)
  (billing-amount uint)
  (next-billing-date uint)
  (payment-method (string-ascii 30))
)
  (let
    (
      (subscription (unwrap! (map-get? subscriptions { subscription-id: subscription-id }) err-not-found))
    )
    (asserts! (is-eq (get owner subscription) tx-sender) err-unauthorized)
    (asserts! (> billing-amount u0) err-invalid-input)
    
    (map-set subscriptions
      { subscription-id: subscription-id }
      (merge subscription {
        billing-amount: billing-amount,
        next-billing-date: next-billing-date,
        payment-method: payment-method,
        updated-at: stacks-block-height
      })
    )
    (ok true)
  )
)

;; Set renewal alert preferences
(define-public (set-renewal-alert
  (subscription-id uint)
  (enabled bool)
  (alert-days-before uint)
  (alert-email (string-ascii 100))
)
  (let
    (
      (subscription (unwrap! (map-get? subscriptions { subscription-id: subscription-id }) err-not-found))
    )
    (asserts! (is-eq (get owner subscription) tx-sender) err-unauthorized)
    
    (map-set renewal-alerts
      { subscription-id: subscription-id }
      {
        enabled: enabled,
        alert-days-before: alert-days-before,
        last-alert-sent: u0,
        alert-email: alert-email
      }
    )
    (ok true)
  )
)

;; Update subscription status
(define-public (update-subscription-status
  (subscription-id uint)
  (new-status (string-ascii 20))
)
  (let
    (
      (subscription (unwrap! (map-get? subscriptions { subscription-id: subscription-id }) err-not-found))
    )
    (asserts! (is-eq (get owner subscription) tx-sender) err-unauthorized)
    
    (map-set subscriptions
      { subscription-id: subscription-id }
      (merge subscription {
        status: new-status,
        updated-at: stacks-block-height
      })
    )
    (ok true)
  )
)

;; Remove subscription
(define-public (remove-subscription (subscription-id uint))
  (let
    (
      (subscription (unwrap! (map-get? subscriptions { subscription-id: subscription-id }) err-not-found))
    )
    (asserts! (is-eq (get owner subscription) tx-sender) err-unauthorized)
    
    (map-delete subscriptions { subscription-id: subscription-id })
    (map-delete renewal-alerts { subscription-id: subscription-id })
    (var-set total-subscriptions (- (var-get total-subscriptions) u1))
    (ok true)
  )
)

;; Register service in discovery registry
(define-public (register-service
  (service-name (string-ascii 50))
  (category (string-ascii 30))
  (average-cost uint)
  (provider (string-ascii 100))
  (description (string-utf8 200))
)
  (let
    (
      (dummy u0)
    )
    (asserts! (is-none (map-get? service-registry { service-name: service-name })) err-already-exists)
    (asserts! (> average-cost u0) err-invalid-input)
    
    (map-set service-registry
      { service-name: service-name }
      {
        category: category,
        average-cost: average-cost,
        provider: provider,
        description: description,
        registered-by: tx-sender,
        registered-at: stacks-block-height
      }
    )
    (ok true)
  )
)

