;; Industrial Hot Work Permit Coordinator
;; A comprehensive fire safety platform for managing welding operations and preventing ignition hazards

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-not-approved (err u105))
(define-constant err-already-approved (err u106))
(define-constant err-inspection-required (err u107))
(define-constant err-permit-expired (err u108))
(define-constant err-permit-active (err u109))

;; Data Variables
(define-data-var next-permit-id uint u1)
(define-data-var next-fire-watch-id uint u1)
(define-data-var next-inspection-id uint u1)
(define-data-var active-permit-count uint u0)

;; Data Maps

;; Hot work permit records
(define-map permits
  { permit-id: uint }
  {
    requester: principal,
    work-location: (string-utf8 100),
    work-type: (string-ascii 50),
    scheduled-start: uint,
    scheduled-end: uint,
    actual-start: uint,
    actual-end: uint,
    status: (string-ascii 20),
    fire-watch-assigned: bool,
    area-inspected: bool,
    approved-by: (optional principal),
    approval-time: uint,
    notes: (string-utf8 256)
  }
)

;; Fire watch personnel assignments
(define-map fire-watch-assignments
  { fire-watch-id: uint }
  {
    permit-id: uint,
    fire-watch-personnel: principal,
    personnel-name: (string-ascii 50),
    assignment-start: uint,
    assignment-end: uint,
    location: (string-utf8 100),
    equipment-verified: bool,
    active: bool
  }
)

;; Area inspection records
(define-map area-inspections
  { inspection-id: uint }
  {
    permit-id: uint,
    inspector: principal,
    inspection-time: uint,
    combustibles-removed: bool,
    fire-extinguisher-present: bool,
    sprinklers-functional: bool,
    ventilation-adequate: bool,
    safety-barriers-installed: bool,
    passed: bool,
    notes: (string-utf8 256)
  }
)

;; Fire extinguisher tracking
(define-map fire-extinguishers
  { location: (string-utf8 100) }
  {
    extinguisher-type: (string-ascii 20),
    last-inspection: uint,
    functional: bool,
    available: bool
  }
)

;; Permit to fire watch mapping
(define-map permit-fire-watch
  { permit-id: uint }
  { fire-watch-id: uint }
)

;; Permit to inspection mapping
(define-map permit-inspection
  { permit-id: uint }
  { inspection-id: uint }
)

;; Active permits by location
(define-map active-permits-by-location
  { location: (string-utf8 100) }
  { permit-ids: (list 10 uint) }
)

;; Completion records
(define-map completion-records
  { permit-id: uint }
  {
    completed-by: principal,
    completion-time: uint,
    post-inspection-passed: bool,
    fire-watch-duration-after: uint,
    incidents-reported: bool,
    notes: (string-utf8 256)
  }
)

;; Read-only functions

(define-read-only (get-permit (permit-id uint))
  (map-get? permits { permit-id: permit-id })
)

(define-read-only (get-fire-watch-assignment (fire-watch-id uint))
  (map-get? fire-watch-assignments { fire-watch-id: fire-watch-id })
)

(define-read-only (get-area-inspection (inspection-id uint))
  (map-get? area-inspections { inspection-id: inspection-id })
)

(define-read-only (get-fire-extinguisher (location (string-utf8 100)))
  (map-get? fire-extinguishers { location: location })
)

(define-read-only (get-completion-record (permit-id uint))
  (map-get? completion-records { permit-id: permit-id })
)

(define-read-only (get-active-permit-count)
  (var-get active-permit-count)
)

(define-read-only (is-permit-approved (permit-id uint))
  (match (map-get? permits { permit-id: permit-id })
    permit (is-eq (get status permit) "approved")
    false
  )
)

(define-read-only (is-area-safe (permit-id uint))
  (match (map-get? permit-inspection { permit-id: permit-id })
    mapping
      (match (map-get? area-inspections { inspection-id: (get inspection-id mapping) })
        inspection (get passed inspection)
        false
      )
    false
  )
)

;; Public functions

;; Issue a new hot work permit
(define-public (issue-permit (work-location (string-utf8 100)) (work-type (string-ascii 50)) (scheduled-start uint) (scheduled-end uint) (notes (string-utf8 256)))
  (let
    (
      (permit-id (var-get next-permit-id))
    )
    (asserts! (> scheduled-end scheduled-start) err-invalid-status)
    (map-set permits
      { permit-id: permit-id }
      {
        requester: tx-sender,
        work-location: work-location,
        work-type: work-type,
        scheduled-start: scheduled-start,
        scheduled-end: scheduled-end,
        actual-start: u0,
        actual-end: u0,
        status: "pending",
        fire-watch-assigned: false,
        area-inspected: false,
        approved-by: none,
        approval-time: u0,
        notes: notes
      }
    )
    (var-set next-permit-id (+ permit-id u1))
    (ok permit-id)
  )
)

;; Assign fire watch personnel
(define-public (assign-fire-watch (permit-id uint) (fire-watch-personnel principal) (personnel-name (string-ascii 50)))
  (let
    (
      (permit (unwrap! (map-get? permits { permit-id: permit-id }) err-not-found))
      (fire-watch-id (var-get next-fire-watch-id))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-eq (get status permit) "pending") err-invalid-status)
    
    (map-set fire-watch-assignments
      { fire-watch-id: fire-watch-id }
      {
        permit-id: permit-id,
        fire-watch-personnel: fire-watch-personnel,
        personnel-name: personnel-name,
        assignment-start: (get scheduled-start permit),
        assignment-end: (get scheduled-end permit),
        location: (get work-location permit),
        equipment-verified: false,
        active: false
      }
    )
    
    (map-set permit-fire-watch
      { permit-id: permit-id }
      { fire-watch-id: fire-watch-id }
    )
    
    (map-set permits
      { permit-id: permit-id }
      (merge permit { fire-watch-assigned: true })
    )
    
    (var-set next-fire-watch-id (+ fire-watch-id u1))
    (ok fire-watch-id)
  )
)

;; Conduct area inspection
(define-public (conduct-inspection 
  (permit-id uint)
  (combustibles-removed bool)
  (fire-extinguisher-present bool)
  (sprinklers-functional bool)
  (ventilation-adequate bool)
  (safety-barriers-installed bool)
  (notes (string-utf8 256))
)
  (let
    (
      (permit (unwrap! (map-get? permits { permit-id: permit-id }) err-not-found))
      (inspection-id (var-get next-inspection-id))
      (passed (and combustibles-removed
                   (and fire-extinguisher-present
                        (and sprinklers-functional
                             (and ventilation-adequate safety-barriers-installed)))))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set area-inspections
      { inspection-id: inspection-id }
      {
        permit-id: permit-id,
        inspector: tx-sender,
        inspection-time: block-height,
        combustibles-removed: combustibles-removed,
        fire-extinguisher-present: fire-extinguisher-present,
        sprinklers-functional: sprinklers-functional,
        ventilation-adequate: ventilation-adequate,
        safety-barriers-installed: safety-barriers-installed,
        passed: passed,
        notes: notes
      }
    )
    
    (map-set permit-inspection
      { permit-id: permit-id }
      { inspection-id: inspection-id }
    )
    
    (map-set permits
      { permit-id: permit-id }
      (merge permit { area-inspected: true })
    )
    
    (var-set next-inspection-id (+ inspection-id u1))
    (ok { inspection-id: inspection-id, passed: passed })
  )
)

;; Approve permit for work to begin
(define-public (approve-permit (permit-id uint))
  (let
    (
      (permit (unwrap! (map-get? permits { permit-id: permit-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (get fire-watch-assigned permit) err-not-approved)
    (asserts! (get area-inspected permit) err-inspection-required)
    (asserts! (is-area-safe permit-id) err-inspection-required)
    (asserts! (is-eq (get status permit) "pending") err-already-approved)
    
    (map-set permits
      { permit-id: permit-id }
      (merge permit {
        status: "approved",
        approved-by: (some tx-sender),
        approval-time: block-height
      })
    )
    
    (var-set active-permit-count (+ (var-get active-permit-count) u1))
    (ok true)
  )
)

;; Start work (activate permit)
(define-public (start-work (permit-id uint))
  (let
    (
      (permit (unwrap! (map-get? permits { permit-id: permit-id }) err-not-found))
      (fire-watch-mapping (unwrap! (map-get? permit-fire-watch { permit-id: permit-id }) err-not-found))
      (fire-watch (unwrap! (map-get? fire-watch-assignments { fire-watch-id: (get fire-watch-id fire-watch-mapping) }) err-not-found))
    )
    (asserts! (or (is-eq tx-sender (get requester permit)) (is-eq tx-sender contract-owner)) err-unauthorized)
    (asserts! (is-eq (get status permit) "approved") err-not-approved)
    
    (map-set permits
      { permit-id: permit-id }
      (merge permit {
        status: "active",
        actual-start: block-height
      })
    )
    
    (map-set fire-watch-assignments
      { fire-watch-id: (get fire-watch-id fire-watch-mapping) }
      (merge fire-watch { active: true })
    )
    
    (ok true)
  )
)

;; Complete work
(define-public (complete-work (permit-id uint) (post-inspection-passed bool) (fire-watch-duration-after uint) (incidents-reported bool) (notes (string-utf8 256)))
  (let
    (
      (permit (unwrap! (map-get? permits { permit-id: permit-id }) err-not-found))
      (fire-watch-mapping (unwrap! (map-get? permit-fire-watch { permit-id: permit-id }) err-not-found))
      (fire-watch (unwrap! (map-get? fire-watch-assignments { fire-watch-id: (get fire-watch-id fire-watch-mapping) }) err-not-found))
    )
    (asserts! (or (is-eq tx-sender (get requester permit)) (is-eq tx-sender contract-owner)) err-unauthorized)
    (asserts! (is-eq (get status permit) "active") err-invalid-status)
    
    (map-set permits
      { permit-id: permit-id }
      (merge permit {
        status: "completed",
        actual-end: block-height
      })
    )
    
    (map-set completion-records
      { permit-id: permit-id }
      {
        completed-by: tx-sender,
        completion-time: block-height,
        post-inspection-passed: post-inspection-passed,
        fire-watch-duration-after: fire-watch-duration-after,
        incidents-reported: incidents-reported,
        notes: notes
      }
    )
    
    (map-set fire-watch-assignments
      { fire-watch-id: (get fire-watch-id fire-watch-mapping) }
      (merge fire-watch { active: false })
    )
    
    (var-set active-permit-count (- (var-get active-permit-count) u1))
    (ok true)
  )
)

;; Revoke permit
(define-public (revoke-permit (permit-id uint) (reason (string-utf8 256)))
  (let
    (
      (permit (unwrap! (map-get? permits { permit-id: permit-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (or (is-eq (get status permit) "approved") (is-eq (get status permit) "active")) err-invalid-status)
    
    (map-set permits
      { permit-id: permit-id }
      (merge permit {
        status: "revoked",
        notes: reason
      })
    )
    
    (if (is-eq (get status permit) "active")
      (var-set active-permit-count (- (var-get active-permit-count) u1))
      true
    )
    
    (ok true)
  )
)

;; Extend permit duration
(define-public (extend-permit (permit-id uint) (new-end uint))
  (let
    (
      (permit (unwrap! (map-get? permits { permit-id: permit-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (or (is-eq (get status permit) "approved") (is-eq (get status permit) "active")) err-invalid-status)
    (asserts! (> new-end (get scheduled-end permit)) err-invalid-status)
    
    (map-set permits
      { permit-id: permit-id }
      (merge permit { scheduled-end: new-end })
    )
    
    (ok true)
  )
)

;; Register fire extinguisher
(define-public (register-fire-extinguisher (location (string-utf8 100)) (extinguisher-type (string-ascii 20)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set fire-extinguishers
      { location: location }
      {
        extinguisher-type: extinguisher-type,
        last-inspection: block-height,
        functional: true,
        available: true
      }
    )
    (ok true)
  )
)

;; Update fire extinguisher status
(define-public (update-fire-extinguisher-status (location (string-utf8 100)) (functional bool) (available bool))
  (let
    (
      (extinguisher (unwrap! (map-get? fire-extinguishers { location: location }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set fire-extinguishers
      { location: location }
      (merge extinguisher {
        functional: functional,
        available: available,
        last-inspection: block-height
      })
    )
    (ok true)
  )
)

;; Verify fire watch equipment
(define-public (verify-fire-watch-equipment (fire-watch-id uint))
  (let
    (
      (fire-watch (unwrap! (map-get? fire-watch-assignments { fire-watch-id: fire-watch-id }) err-not-found))
    )
    (asserts! (or (is-eq tx-sender contract-owner) (is-eq tx-sender (get fire-watch-personnel fire-watch))) err-unauthorized)
    (map-set fire-watch-assignments
      { fire-watch-id: fire-watch-id }
      (merge fire-watch { equipment-verified: true })
    )
    (ok true)
  )
)


;; title: hot-work-permit-coordinator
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

