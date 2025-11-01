;; VMS Compliance Oracle Contract
;; Vessel Monitoring System oracle to enforce geofencing and bycatch rules

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-authorized (err u201))
(define-constant err-vessel-not-registered (err u202))
(define-constant err-already-registered (err u203))
(define-constant err-invalid-coordinates (err u204))
(define-constant err-geofence-violation (err u205))
(define-constant err-bycatch-exceeded (err u206))
(define-constant err-vessel-suspended (err u207))
(define-constant err-invalid-zone (err u208))
(define-constant err-oracle-not-authorized (err u209))
(define-constant err-invalid-report (err u210))

;; Data Variables
(define-data-var next-vessel-id uint u1)
(define-data-var next-zone-id uint u1)
(define-data-var next-report-id uint u1)

;; Data Maps

;; Registered vessels
(define-map vessels
  { vessel-id: uint }
  {
    operator: principal,
    vessel-name: (string-ascii 50),
    registration: (string-ascii 50),
    active: bool,
    compliance-score: uint,
    suspended: bool
  }
)

;; Vessel telemetry data
(define-map vessel-telemetry
  { vessel-id: uint, timestamp: uint }
  {
    latitude: int,
    longitude: int,
    speed: uint,
    heading: uint
  }
)

;; Geofence zones
(define-map geofence-zones
  { zone-id: uint }
  {
    name: (string-ascii 50),
    min-lat: int,
    max-lat: int,
    min-lon: int,
    max-lon: int,
    zone-type: (string-ascii 20),
    active: bool
  }
)

;; Bycatch tracking per vessel
(define-map vessel-bycatch
  { vessel-id: uint, species-id: uint, period: uint }
  { amount: uint, limit: uint }
)

;; Compliance violations
(define-map violations
  { violation-id: uint }
  {
    vessel-id: uint,
    violation-type: (string-ascii 50),
    timestamp: uint,
    severity: uint,
    resolved: bool
  }
)

;; Authorized oracles
(define-map authorized-oracles
  { oracle: principal }
  { authorized: bool, reports-submitted: uint }
)

;; Vessel compliance reports
(define-map compliance-reports
  { report-id: uint }
  {
    vessel-id: uint,
    reporter: principal,
    timestamp: uint,
    compliant: bool,
    notes: (string-ascii 200)
  }
)

;; Latest position per vessel
(define-map latest-positions
  { vessel-id: uint }
  { latitude: int, longitude: int, timestamp: uint }
)

;; Read-only functions

(define-read-only (get-vessel (vessel-id uint))
  (map-get? vessels { vessel-id: vessel-id })
)

(define-read-only (get-vessel-telemetry (vessel-id uint) (timestamp uint))
  (map-get? vessel-telemetry { vessel-id: vessel-id, timestamp: timestamp })
)

(define-read-only (get-geofence-zone (zone-id uint))
  (map-get? geofence-zones { zone-id: zone-id })
)

(define-read-only (get-vessel-bycatch (vessel-id uint) (species-id uint) (period uint))
  (default-to { amount: u0, limit: u0 }
    (map-get? vessel-bycatch { vessel-id: vessel-id, species-id: species-id, period: period })
  )
)

(define-read-only (get-violation (violation-id uint))
  (map-get? violations { violation-id: violation-id })
)

(define-read-only (is-oracle-authorized (oracle principal))
  (default-to false
    (get authorized (map-get? authorized-oracles { oracle: oracle }))
  )
)

(define-read-only (get-compliance-report (report-id uint))
  (map-get? compliance-reports { report-id: report-id })
)

(define-read-only (get-latest-position (vessel-id uint))
  (map-get? latest-positions { vessel-id: vessel-id })
)

(define-read-only (is-vessel-suspended (vessel-id uint))
  (match (map-get? vessels { vessel-id: vessel-id })
    vessel-data (get suspended vessel-data)
    false
  )
)

;; Private helper functions

(define-private (is-within-zone (lat int) (lon int) (zone-id uint))
  (match (map-get? geofence-zones { zone-id: zone-id })
    zone (and
      (and (>= lat (get min-lat zone)) (<= lat (get max-lat zone)))
      (and (>= lon (get min-lon zone)) (<= lon (get max-lon zone)))
      (get active zone)
    )
    false
  )
)

(define-private (update-compliance-score (vessel-id uint) (change int))
  (match (map-get? vessels { vessel-id: vessel-id })
    vessel-data
      (let
        (
          (current-score (get compliance-score vessel-data))
          (new-score (if (< change 0)
            (if (> current-score (to-uint (* change -1)))
              (- current-score (to-uint (* change -1)))
              u0
            )
            (+ current-score (to-uint change))
          ))
        )
        (map-set vessels
          { vessel-id: vessel-id }
          (merge vessel-data { compliance-score: new-score })
        )
        true
      )
    false
  )
)

;; Public functions

;; Register a new vessel
(define-public (register-vessel (operator principal) (vessel-name (string-ascii 50)) (registration (string-ascii 50)))
  (let
    (
      (vessel-id (var-get next-vessel-id))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set vessels
      { vessel-id: vessel-id }
      {
        operator: operator,
        vessel-name: vessel-name,
        registration: registration,
        active: true,
        compliance-score: u100,
        suspended: false
      }
    )
    (var-set next-vessel-id (+ vessel-id u1))
    (ok vessel-id)
  )
)

;; Authorize an oracle
(define-public (authorize-oracle (oracle principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-oracles
      { oracle: oracle }
      { authorized: true, reports-submitted: u0 }
    )
    (ok true)
  )
)

;; Revoke oracle authorization
(define-public (revoke-oracle (oracle principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (match (map-get? authorized-oracles { oracle: oracle })
      oracle-data (map-set authorized-oracles
        { oracle: oracle }
        (merge oracle-data { authorized: false })
      )
      false
    )
    (ok true)
  )
)

;; Submit vessel telemetry data
(define-public (submit-telemetry (vessel-id uint) (latitude int) (longitude int) (speed uint) (heading uint))
  (let
    (
      (timestamp stacks-block-height)
      (vessel (unwrap! (map-get? vessels { vessel-id: vessel-id }) err-vessel-not-registered))
    )
    (asserts! (is-oracle-authorized tx-sender) err-oracle-not-authorized)
    (asserts! (get active vessel) err-vessel-not-registered)
    (asserts! (not (get suspended vessel)) err-vessel-suspended)
    
    ;; Store telemetry
    (map-set vessel-telemetry
      { vessel-id: vessel-id, timestamp: timestamp }
      {
        latitude: latitude,
        longitude: longitude,
        speed: speed,
        heading: heading
      }
    )
    
    ;; Update latest position
    (map-set latest-positions
      { vessel-id: vessel-id }
      { latitude: latitude, longitude: longitude, timestamp: timestamp }
    )
    
    (ok true)
  )
)

;; Create a geofence zone
(define-public (create-geofence (name (string-ascii 50)) (min-lat int) (max-lat int) (min-lon int) (max-lon int) (zone-type (string-ascii 20)))
  (let
    (
      (zone-id (var-get next-zone-id))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (< min-lat max-lat) err-invalid-coordinates)
    (asserts! (< min-lon max-lon) err-invalid-coordinates)
    (map-set geofence-zones
      { zone-id: zone-id }
      {
        name: name,
        min-lat: min-lat,
        max-lat: max-lat,
        min-lon: min-lon,
        max-lon: max-lon,
        zone-type: zone-type,
        active: true
      }
    )
    (var-set next-zone-id (+ zone-id u1))
    (ok zone-id)
  )
)

;; Check if vessel is in allowed zone
(define-public (check-geofence (vessel-id uint) (zone-id uint))
  (let
    (
      (position (unwrap! (map-get? latest-positions { vessel-id: vessel-id }) err-vessel-not-registered))
      (in-zone (is-within-zone (get latitude position) (get longitude position) zone-id))
    )
    (if in-zone
      (ok true)
      (ok false)
    )
  )
)

;; Report bycatch for a vessel
(define-public (report-bycatch (vessel-id uint) (species-id uint) (amount uint) (period uint))
  (let
    (
      (current-bycatch (get-vessel-bycatch vessel-id species-id period))
      (new-amount (+ (get amount current-bycatch) amount))
      (limit (get limit current-bycatch))
    )
    (asserts! (is-oracle-authorized tx-sender) err-oracle-not-authorized)
    (unwrap! (map-get? vessels { vessel-id: vessel-id }) err-vessel-not-registered)
    
    (map-set vessel-bycatch
      { vessel-id: vessel-id, species-id: species-id, period: period }
      { amount: new-amount, limit: limit }
    )
    
    ;; Check if limit exceeded
    (if (and (> limit u0) (> new-amount limit))
      (begin
        (try! (record-violation vessel-id "Bycatch limit exceeded" u8))
        (ok false)
      )
      (ok true)
    )
  )
)

;; Set bycatch limit
(define-public (set-bycatch-limit (vessel-id uint) (species-id uint) (period uint) (limit uint))
  (let
    (
      (current-bycatch (get-vessel-bycatch vessel-id species-id period))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set vessel-bycatch
      { vessel-id: vessel-id, species-id: species-id, period: period }
      { amount: (get amount current-bycatch), limit: limit }
    )
    (ok true)
  )
)

;; Record a compliance violation
(define-public (record-violation (vessel-id uint) (violation-type (string-ascii 50)) (severity uint))
  (let
    (
      (violation-id (var-get next-report-id))
    )
    (asserts! (or (is-eq tx-sender contract-owner) (is-oracle-authorized tx-sender)) err-not-authorized)
    (unwrap! (map-get? vessels { vessel-id: vessel-id }) err-vessel-not-registered)
    
    (map-set violations
      { violation-id: violation-id }
      {
        vessel-id: vessel-id,
        violation-type: violation-type,
        timestamp: stacks-block-height,
        severity: severity,
        resolved: false
      }
    )
    
    ;; Decrease compliance score
    (update-compliance-score vessel-id (* -1 (to-int severity)))
    
    ;; Suspend if severity is high
    (if (>= severity u9)
      (try! (suspend-vessel vessel-id))
      true
    )
    
    (var-set next-report-id (+ violation-id u1))
    (ok violation-id)
  )
)

;; Suspend a vessel
(define-public (suspend-vessel (vessel-id uint))
  (let
    (
      (vessel (unwrap! (map-get? vessels { vessel-id: vessel-id }) err-vessel-not-registered))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set vessels
      { vessel-id: vessel-id }
      (merge vessel { suspended: true })
    )
    (ok true)
  )
)

;; Reinstate a suspended vessel
(define-public (reinstate-vessel (vessel-id uint))
  (let
    (
      (vessel (unwrap! (map-get? vessels { vessel-id: vessel-id }) err-vessel-not-registered))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set vessels
      { vessel-id: vessel-id }
      (merge vessel { suspended: false })
    )
    (ok true)
  )
)

;; Submit compliance report
(define-public (submit-compliance-report (vessel-id uint) (compliant bool) (notes (string-ascii 200)))
  (let
    (
      (report-id (var-get next-report-id))
      (oracle-data (unwrap! (map-get? authorized-oracles { oracle: tx-sender }) err-oracle-not-authorized))
    )
    (asserts! (get authorized oracle-data) err-oracle-not-authorized)
    (unwrap! (map-get? vessels { vessel-id: vessel-id }) err-vessel-not-registered)
    
    (map-set compliance-reports
      { report-id: report-id }
      {
        vessel-id: vessel-id,
        reporter: tx-sender,
        timestamp: stacks-block-height,
        compliant: compliant,
        notes: notes
      }
    )
    
    ;; Update oracle stats
    (map-set authorized-oracles
      { oracle: tx-sender }
      (merge oracle-data { reports-submitted: (+ (get reports-submitted oracle-data) u1) })
    )
    
    ;; Adjust compliance score
    (if compliant
      (update-compliance-score vessel-id 5)
      (update-compliance-score vessel-id -10)
    )
    
    (var-set next-report-id (+ report-id u1))
    (ok report-id)
  )
)

;; Deactivate a geofence zone
(define-public (deactivate-zone (zone-id uint))
  (let
    (
      (zone (unwrap! (map-get? geofence-zones { zone-id: zone-id }) err-invalid-zone))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set geofence-zones
      { zone-id: zone-id }
      (merge zone { active: false })
    )
    (ok true)
  )
)

;; Resolve a violation
(define-public (resolve-violation (violation-id uint))
  (let
    (
      (violation (unwrap! (map-get? violations { violation-id: violation-id }) err-invalid-report))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set violations
      { violation-id: violation-id }
      (merge violation { resolved: true })
    )
    (ok true)
  )
)

;; title: vms-compliance-oracle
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

