;; Maintenance History Contract
;; Smart contract to record verified maintenance events and approvals

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-unauthorized (err u202))
(define-constant err-invalid-input (err u203))
(define-constant err-invalid-type (err u204))
(define-constant err-already-approved (err u205))
(define-constant err-not-approved (err u206))

;; Maintenance type constants
(define-constant maint-routine-inspection u1)
(define-constant maint-preventive u2)
(define-constant maint-corrective u3)
(define-constant maint-major-overhaul u4)
(define-constant maint-modification u5)
(define-constant maint-repair u6)
(define-constant maint-emergency u7)

;; Approval status constants
(define-constant approval-pending u1)
(define-constant approval-approved u2)
(define-constant approval-rejected u3)
(define-constant approval-under-review u4)

;; Data Variables
(define-data-var maintenance-counter uint u0)

;; Data Maps
(define-map maintenance-events
    { maintenance-id: uint }
    {
        aircraft-id: uint,
        maintenance-type: uint,
        description: (string-ascii 300),
        performed-by: principal,
        facility-name: (string-ascii 100),
        facility-certification: (string-ascii 50),
        parts-replaced: (string-ascii 200),
        labor-hours: uint,
        cost: uint,
        performed-at: uint,
        next-due: (optional uint),
        approval-status: uint,
        approved-by: (optional principal),
        approved-at: (optional uint)
    }
)

(define-map aircraft-maintenance-index
    { aircraft-id: uint, maintenance-index: uint }
    { maintenance-id: uint }
)

(define-map aircraft-maintenance-counter
    { aircraft-id: uint }
    { count: uint }
)

(define-map maintenance-facility-certifications
    { facility: principal }
    {
        certified: bool,
        facility-name: (string-ascii 100),
        certification-number: (string-ascii 50),
        certification-expiry: uint,
        country: (string-ascii 50)
    }
)

(define-map aviation-authorities
    { authority: principal }
    {
        authorized: bool,
        authority-name: (string-ascii 100),
        country: (string-ascii 50)
    }
)

(define-map maintenance-inspections
    { maintenance-id: uint, inspection-index: uint }
    {
        inspector: principal,
        inspection-date: uint,
        findings: (string-ascii 200),
        passed: bool,
        follow-up-required: bool
    }
)

(define-map inspection-counter
    { maintenance-id: uint }
    { count: uint }
)

(define-map compliance-records
    { maintenance-id: uint }
    {
        regulation-reference: (string-ascii 100),
        compliance-verified: bool,
        verified-by: principal,
        verified-at: uint
    }
)

;; Authorization Functions
(define-public (certify-maintenance-facility
    (facility principal)
    (facility-name (string-ascii 100))
    (certification-number (string-ascii 50))
    (certification-expiry uint)
    (country (string-ascii 50))
)
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set maintenance-facility-certifications
            { facility: facility }
            {
                certified: true,
                facility-name: facility-name,
                certification-number: certification-number,
                certification-expiry: certification-expiry,
                country: country
            }
        ))
    )
)

(define-public (revoke-facility-certification (facility principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (let
            (
                (facility-info (unwrap! (map-get? maintenance-facility-certifications { facility: facility }) err-not-found))
            )
            (ok (map-set maintenance-facility-certifications
                { facility: facility }
                (merge facility-info { certified: false })
            ))
        )
    )
)

(define-public (authorize-aviation-authority
    (authority principal)
    (authority-name (string-ascii 100))
    (country (string-ascii 50))
)
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set aviation-authorities
            { authority: authority }
            {
                authorized: true,
                authority-name: authority-name,
                country: country
            }
        ))
    )
)

(define-public (revoke-authority (authority principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (let
            (
                (authority-info (unwrap! (map-get? aviation-authorities { authority: authority }) err-not-found))
            )
            (ok (map-set aviation-authorities
                { authority: authority }
                (merge authority-info { authorized: false })
            ))
        )
    )
)

(define-read-only (is-certified-facility (facility principal))
    (default-to false (get certified (map-get? maintenance-facility-certifications { facility: facility })))
)

(define-read-only (is-authorized-authority (authority principal))
    (default-to false (get authorized (map-get? aviation-authorities { authority: authority })))
)

;; Private Functions
(define-private (is-valid-maintenance-type (maint-type uint))
    (and (>= maint-type maint-routine-inspection) (<= maint-type maint-emergency))
)

(define-private (is-valid-approval-status (status uint))
    (and (>= status approval-pending) (<= status approval-under-review))
)

;; Public Functions
(define-public (record-maintenance-event
    (aircraft-id uint)
    (maintenance-type uint)
    (description (string-ascii 300))
    (facility-name (string-ascii 100))
    (facility-certification (string-ascii 50))
    (parts-replaced (string-ascii 200))
    (labor-hours uint)
    (cost uint)
    (next-due (optional uint))
)
    (let
        (
            (new-maintenance-id (+ (var-get maintenance-counter) u1))
            (aircraft-maint-count (default-to u0 (get count (map-get? aircraft-maintenance-counter { aircraft-id: aircraft-id }))))
        )
        (asserts! (is-certified-facility tx-sender) err-unauthorized)
        (asserts! (is-valid-maintenance-type maintenance-type) err-invalid-type)
        (asserts! (> (len description) u0) err-invalid-input)
        (asserts! (> labor-hours u0) err-invalid-input)
        
        (map-set maintenance-events
            { maintenance-id: new-maintenance-id }
            {
                aircraft-id: aircraft-id,
                maintenance-type: maintenance-type,
                description: description,
                performed-by: tx-sender,
                facility-name: facility-name,
                facility-certification: facility-certification,
                parts-replaced: parts-replaced,
                labor-hours: labor-hours,
                cost: cost,
                performed-at: stacks-block-height,
                next-due: next-due,
                approval-status: approval-pending,
                approved-by: none,
                approved-at: none
            }
        )
        
        (map-set aircraft-maintenance-index
            { aircraft-id: aircraft-id, maintenance-index: aircraft-maint-count }
            { maintenance-id: new-maintenance-id }
        )
        
        (map-set aircraft-maintenance-counter
            { aircraft-id: aircraft-id }
            { count: (+ aircraft-maint-count u1) }
        )
        
        (var-set maintenance-counter new-maintenance-id)
        (ok new-maintenance-id)
    )
)

(define-public (approve-maintenance (maintenance-id uint) (comments (string-ascii 200)))
    (let
        (
            (maintenance (unwrap! (map-get? maintenance-events { maintenance-id: maintenance-id }) err-not-found))
        )
        (asserts! (is-authorized-authority tx-sender) err-unauthorized)
        (asserts! (is-eq (get approval-status maintenance) approval-pending) err-already-approved)
        
        (map-set maintenance-events
            { maintenance-id: maintenance-id }
            (merge maintenance {
                approval-status: approval-approved,
                approved-by: (some tx-sender),
                approved-at: (some stacks-block-height)
            })
        )
        
        (ok true)
    )
)

(define-public (reject-maintenance (maintenance-id uint) (reason (string-ascii 200)))
    (let
        (
            (maintenance (unwrap! (map-get? maintenance-events { maintenance-id: maintenance-id }) err-not-found))
        )
        (asserts! (is-authorized-authority tx-sender) err-unauthorized)
        (asserts! (is-eq (get approval-status maintenance) approval-pending) err-already-approved)
        
        (map-set maintenance-events
            { maintenance-id: maintenance-id }
            (merge maintenance {
                approval-status: approval-rejected,
                approved-by: (some tx-sender),
                approved-at: (some stacks-block-height)
            })
        )
        
        (ok true)
    )
)

(define-public (add-inspection-record
    (maintenance-id uint)
    (findings (string-ascii 200))
    (passed bool)
    (follow-up-required bool)
)
    (let
        (
            (maintenance (unwrap! (map-get? maintenance-events { maintenance-id: maintenance-id }) err-not-found))
            (inspection-count (default-to u0 (get count (map-get? inspection-counter { maintenance-id: maintenance-id }))))
        )
        (asserts! (is-authorized-authority tx-sender) err-unauthorized)
        
        (map-set maintenance-inspections
            { maintenance-id: maintenance-id, inspection-index: inspection-count }
            {
                inspector: tx-sender,
                inspection-date: stacks-block-height,
                findings: findings,
                passed: passed,
                follow-up-required: follow-up-required
            }
        )
        
        (map-set inspection-counter
            { maintenance-id: maintenance-id }
            { count: (+ inspection-count u1) }
        )
        
        (ok true)
    )
)

(define-public (verify-compliance
    (maintenance-id uint)
    (regulation-reference (string-ascii 100))
)
    (let
        (
            (maintenance (unwrap! (map-get? maintenance-events { maintenance-id: maintenance-id }) err-not-found))
        )
        (asserts! (is-authorized-authority tx-sender) err-unauthorized)
        (asserts! (is-eq (get approval-status maintenance) approval-approved) err-not-approved)
        
        (map-set compliance-records
            { maintenance-id: maintenance-id }
            {
                regulation-reference: regulation-reference,
                compliance-verified: true,
                verified-by: tx-sender,
                verified-at: stacks-block-height
            }
        )
        
        (ok true)
    )
)

;; Read-only Functions
(define-read-only (get-maintenance-event (maintenance-id uint))
    (ok (map-get? maintenance-events { maintenance-id: maintenance-id }))
)

(define-read-only (get-aircraft-maintenance
    (aircraft-id uint)
    (maintenance-index uint)
)
    (match (map-get? aircraft-maintenance-index { aircraft-id: aircraft-id, maintenance-index: maintenance-index })
        index-data (ok (map-get? maintenance-events { maintenance-id: (get maintenance-id index-data) }))
        (ok none)
    )
)

(define-read-only (get-aircraft-maintenance-count (aircraft-id uint))
    (ok (default-to u0 (get count (map-get? aircraft-maintenance-counter { aircraft-id: aircraft-id }))))
)

(define-read-only (get-inspection-record (maintenance-id uint) (inspection-index uint))
    (ok (map-get? maintenance-inspections { maintenance-id: maintenance-id, inspection-index: inspection-index }))
)

(define-read-only (get-inspection-count (maintenance-id uint))
    (ok (default-to u0 (get count (map-get? inspection-counter { maintenance-id: maintenance-id }))))
)

(define-read-only (get-compliance-record (maintenance-id uint))
    (ok (map-get? compliance-records { maintenance-id: maintenance-id }))
)

(define-read-only (get-facility-info (facility principal))
    (ok (map-get? maintenance-facility-certifications { facility: facility }))
)

(define-read-only (get-authority-info (authority principal))
    (ok (map-get? aviation-authorities { authority: authority }))
)

(define-read-only (get-total-maintenance-events)
    (ok (var-get maintenance-counter))
)

(define-read-only (get-contract-owner)
    (ok contract-owner)
)

