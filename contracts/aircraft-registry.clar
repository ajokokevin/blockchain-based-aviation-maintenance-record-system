;; Aircraft Registry Smart Contract
;; Smart contract to register aircraft and associate maintenance records

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-invalid-input (err u105))

;; Aircraft status constants
(define-constant status-active u1)
(define-constant status-maintenance u2)
(define-constant status-grounded u3)
(define-constant status-retired u4)
(define-constant status-sold u5)

;; Data Variables
(define-data-var aircraft-counter uint u0)

;; Data Maps
(define-map aircraft-records
    { aircraft-id: uint }
    {
        tail-number: (string-ascii 20),
        manufacturer: (string-ascii 50),
        model: (string-ascii 50),
        year-manufactured: uint,
        serial-number: (string-ascii 50),
        owner: principal,
        operator: principal,
        registration-country: (string-ascii 50),
        status: uint,
        total-flight-hours: uint,
        last-inspection-date: uint,
        next-inspection-due: uint,
        registered-at: uint,
        last-updated: uint
    }
)

(define-map tail-number-to-id
    { tail-number: (string-ascii 20) }
    { aircraft-id: uint }
)

(define-map aircraft-ownership-history
    { aircraft-id: uint, history-index: uint }
    {
        previous-owner: principal,
        new-owner: principal,
        transfer-date: uint,
        transfer-type: (string-ascii 50)
    }
)

(define-map ownership-history-counter
    { aircraft-id: uint }
    { count: uint }
)

(define-map maintenance-record-count
    { aircraft-id: uint }
    { count: uint }
)

(define-map authorized-registrars
    { registrar: principal }
    { authorized: bool, organization: (string-ascii 100) }
)

(define-map aircraft-status-history
    { aircraft-id: uint, status-index: uint }
    {
        previous-status: uint,
        new-status: uint,
        changed-at: uint,
        changed-by: principal,
        reason: (string-ascii 200)
    }
)

(define-map status-history-counter
    { aircraft-id: uint }
    { count: uint }
)

;; Authorization Functions
(define-public (authorize-registrar (registrar principal) (organization (string-ascii 100)))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set authorized-registrars
            { registrar: registrar }
            { authorized: true, organization: organization }
        ))
    )
)

(define-public (revoke-registrar (registrar principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (let
            (
                (registrar-info (unwrap! (map-get? authorized-registrars { registrar: registrar }) err-not-found))
            )
            (ok (map-set authorized-registrars
                { registrar: registrar }
                (merge registrar-info { authorized: false })
            ))
        )
    )
)

(define-read-only (is-authorized-registrar (registrar principal))
    (default-to false (get authorized (map-get? authorized-registrars { registrar: registrar })))
)

;; Private Functions
(define-private (is-valid-status (status uint))
    (and (>= status status-active) (<= status status-sold))
)

(define-private (add-status-change (aircraft-id uint) (previous-status uint) (new-status uint) (reason (string-ascii 200)))
    (let
        (
            (current-count (default-to u0 (get count (map-get? status-history-counter { aircraft-id: aircraft-id }))))
        )
        (map-set aircraft-status-history
            { aircraft-id: aircraft-id, status-index: current-count }
            {
                previous-status: previous-status,
                new-status: new-status,
                changed-at: stacks-block-height,
                changed-by: tx-sender,
                reason: reason
            }
        )
        (map-set status-history-counter
            { aircraft-id: aircraft-id }
            { count: (+ current-count u1) }
        )
    )
)

;; Public Functions
(define-public (register-aircraft
    (tail-number (string-ascii 20))
    (manufacturer (string-ascii 50))
    (model (string-ascii 50))
    (year-manufactured uint)
    (serial-number (string-ascii 50))
    (owner principal)
    (operator principal)
    (registration-country (string-ascii 50))
    (total-flight-hours uint)
)
    (let
        (
            (new-aircraft-id (+ (var-get aircraft-counter) u1))
            (existing-aircraft (map-get? tail-number-to-id { tail-number: tail-number }))
        )
        (asserts! (or (is-eq tx-sender contract-owner) (is-authorized-registrar tx-sender)) err-unauthorized)
        (asserts! (is-none existing-aircraft) err-already-exists)
        (asserts! (> (len tail-number) u0) err-invalid-input)
        (asserts! (> (len manufacturer) u0) err-invalid-input)
        (asserts! (> (len model) u0) err-invalid-input)
        (asserts! (> year-manufactured u1900) err-invalid-input)
        
        (map-set aircraft-records
            { aircraft-id: new-aircraft-id }
            {
                tail-number: tail-number,
                manufacturer: manufacturer,
                model: model,
                year-manufactured: year-manufactured,
                serial-number: serial-number,
                owner: owner,
                operator: operator,
                registration-country: registration-country,
                status: status-active,
                total-flight-hours: total-flight-hours,
                last-inspection-date: stacks-block-height,
                next-inspection-due: (+ stacks-block-height u52560),
                registered-at: stacks-block-height,
                last-updated: stacks-block-height
            }
        )
        
        (map-set tail-number-to-id
            { tail-number: tail-number }
            { aircraft-id: new-aircraft-id }
        )
        
        (var-set aircraft-counter new-aircraft-id)
        (ok new-aircraft-id)
    )
)

(define-public (update-aircraft-status (aircraft-id uint) (new-status uint) (reason (string-ascii 200)))
    (let
        (
            (aircraft (unwrap! (map-get? aircraft-records { aircraft-id: aircraft-id }) err-not-found))
            (current-status (get status aircraft))
        )
        (asserts! (or (is-eq tx-sender (get owner aircraft)) (is-authorized-registrar tx-sender)) err-unauthorized)
        (asserts! (is-valid-status new-status) err-invalid-status)
        
        (map-set aircraft-records
            { aircraft-id: aircraft-id }
            (merge aircraft { status: new-status, last-updated: stacks-block-height })
        )
        
        (add-status-change aircraft-id current-status new-status reason)
        (ok true)
    )
)

(define-public (transfer-ownership (aircraft-id uint) (new-owner principal) (transfer-type (string-ascii 50)))
    (let
        (
            (aircraft (unwrap! (map-get? aircraft-records { aircraft-id: aircraft-id }) err-not-found))
            (current-owner (get owner aircraft))
            (history-count (default-to u0 (get count (map-get? ownership-history-counter { aircraft-id: aircraft-id }))))
        )
        (asserts! (is-eq tx-sender current-owner) err-unauthorized)
        
        (map-set aircraft-records
            { aircraft-id: aircraft-id }
            (merge aircraft { owner: new-owner, last-updated: stacks-block-height })
        )
        
        (map-set aircraft-ownership-history
            { aircraft-id: aircraft-id, history-index: history-count }
            {
                previous-owner: current-owner,
                new-owner: new-owner,
                transfer-date: stacks-block-height,
                transfer-type: transfer-type
            }
        )
        
        (map-set ownership-history-counter
            { aircraft-id: aircraft-id }
            { count: (+ history-count u1) }
        )
        
        (ok true)
    )
)

(define-public (update-flight-hours (aircraft-id uint) (new-flight-hours uint))
    (let
        (
            (aircraft (unwrap! (map-get? aircraft-records { aircraft-id: aircraft-id }) err-not-found))
        )
        (asserts! (or (is-eq tx-sender (get operator aircraft)) (is-authorized-registrar tx-sender)) err-unauthorized)
        (asserts! (>= new-flight-hours (get total-flight-hours aircraft)) err-invalid-input)
        
        (map-set aircraft-records
            { aircraft-id: aircraft-id }
            (merge aircraft { total-flight-hours: new-flight-hours, last-updated: stacks-block-height })
        )
        
        (ok true)
    )
)

(define-public (update-inspection-dates (aircraft-id uint) (last-inspection uint) (next-inspection uint))
    (let
        (
            (aircraft (unwrap! (map-get? aircraft-records { aircraft-id: aircraft-id }) err-not-found))
        )
        (asserts! (is-authorized-registrar tx-sender) err-unauthorized)
        (asserts! (< last-inspection next-inspection) err-invalid-input)
        
        (map-set aircraft-records
            { aircraft-id: aircraft-id }
            (merge aircraft {
                last-inspection-date: last-inspection,
                next-inspection-due: next-inspection,
                last-updated: stacks-block-height
            })
        )
        
        (ok true)
    )
)

;; Read-only Functions
(define-read-only (get-aircraft (aircraft-id uint))
    (ok (map-get? aircraft-records { aircraft-id: aircraft-id }))
)

(define-read-only (get-aircraft-by-tail-number (tail-number (string-ascii 20)))
    (match (map-get? tail-number-to-id { tail-number: tail-number })
        tail-data (ok (map-get? aircraft-records { aircraft-id: (get aircraft-id tail-data) }))
        (ok none)
    )
)

(define-read-only (get-aircraft-status (aircraft-id uint))
    (ok (get status (unwrap! (map-get? aircraft-records { aircraft-id: aircraft-id }) err-not-found)))
)

(define-read-only (get-ownership-history (aircraft-id uint) (history-index uint))
    (ok (map-get? aircraft-ownership-history { aircraft-id: aircraft-id, history-index: history-index }))
)

(define-read-only (get-ownership-history-count (aircraft-id uint))
    (ok (default-to u0 (get count (map-get? ownership-history-counter { aircraft-id: aircraft-id }))))
)

(define-read-only (get-status-history (aircraft-id uint) (status-index uint))
    (ok (map-get? aircraft-status-history { aircraft-id: aircraft-id, status-index: status-index }))
)

(define-read-only (get-status-history-count (aircraft-id uint))
    (ok (default-to u0 (get count (map-get? status-history-counter { aircraft-id: aircraft-id }))))
)

(define-read-only (get-total-aircraft)
    (ok (var-get aircraft-counter))
)

(define-read-only (get-maintenance-record-count (aircraft-id uint))
    (ok (default-to u0 (get count (map-get? maintenance-record-count { aircraft-id: aircraft-id }))))
)

(define-read-only (get-contract-owner)
    (ok contract-owner)
)

