;; Hospital Credentialing Primary Source Verification Contract
;; Verifies physician licenses, board certifications, training, and malpractice history

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-params (err u103))
(define-constant err-already-verified (err u104))
(define-constant err-expired (err u105))
(define-constant err-incomplete (err u106))
(define-constant err-not-authorized-source (err u107))
(define-constant err-invalid-status (err u108))

;; Data Variables
(define-data-var provider-nonce uint u0)
(define-data-var license-nonce uint u0)
(define-data-var certification-nonce uint u0)
(define-data-var training-nonce uint u0)
(define-data-var claim-nonce uint u0)
(define-data-var source-nonce uint u0)
(define-data-var min-credentials-required uint u3) ;; Minimum credentials for full approval

;; Data Maps
(define-map providers
  { provider-id: uint }
  {
    name: (string-ascii 100),
    degree: (string-ascii 20),
    email: (string-ascii 100),
    status: (string-ascii 20),
    registered-by: principal,
    registered-at: uint,
    credentials-count: uint,
    last-verified: uint
  }
)

(define-map medical-licenses
  { license-id: uint }
  {
    provider-id: uint,
    state: (string-ascii 2),
    license-number: (string-ascii 50),
    issue-date: uint,
    expiry-date: uint,
    verified-by: principal,
    verified-at: uint,
    status: (string-ascii 20),
    verification-source: (optional uint)
  }
)

(define-map board-certifications
  { certification-id: uint }
  {
    provider-id: uint,
    board-name: (string-ascii 100),
    specialty: (string-ascii 100),
    certification-date: uint,
    expiry-date: uint,
    verified-by: principal,
    verified-at: uint,
    status: (string-ascii 20),
    moc-required: bool
  }
)

(define-map training-records
  { training-id: uint }
  {
    provider-id: uint,
    institution: (string-ascii 150),
    program-type: (string-ascii 50),
    specialty: (string-ascii 100),
    start-date: uint,
    completion-date: uint,
    verified-by: principal,
    verified-at: uint,
    accredited: bool
  }
)

(define-map malpractice-claims
  { claim-id: uint }
  {
    provider-id: uint,
    claim-description: (string-ascii 200),
    settlement-amount: uint,
    claim-date: uint,
    resolution-status: (string-ascii 50),
    reported-by: principal,
    reported-at: uint,
    npdb-reported: bool
  }
)

(define-map verification-sources
  { source-id: uint }
  {
    source-name: (string-ascii 150),
    source-type: (string-ascii 50),
    authorized: bool,
    authorized-by: principal,
    authorized-at: uint,
    verifications-completed: uint,
    average-turnaround: uint,
    reliability-score: uint
  }
)

(define-map provider-licenses
  { provider-id: uint, state: (string-ascii 2) }
  { license-id: uint }
)

(define-map provider-certifications
  { provider-id: uint, specialty: (string-ascii 100) }
  { certification-id: uint }
)

(define-map provider-training
  { provider-id: uint, program-type: (string-ascii 50) }
  { training-id: uint }
)

(define-map provider-file-status
  { provider-id: uint }
  {
    licenses-verified: uint,
    certifications-verified: uint,
    training-verified: uint,
    malpractice-checked: bool,
    file-complete: bool,
    approval-status: (string-ascii 20),
    approved-by: (optional principal),
    approved-at: (optional uint)
  }
)

;; Public Functions

;; Register Provider
(define-public (register-provider (name (string-ascii 100)) (degree (string-ascii 20)) (email (string-ascii 100)))
  (let
    (
      (provider-id (+ (var-get provider-nonce) u1))
    )
    (asserts! (> (len name) u0) err-invalid-params)
    (asserts! (> (len email) u0) err-invalid-params)
    
    (map-set providers
      { provider-id: provider-id }
      {
        name: name,
        degree: degree,
        email: email,
        status: "pending",
        registered-by: tx-sender,
        registered-at: block-height,
        credentials-count: u0,
        last-verified: block-height
      }
    )
    
    (map-set provider-file-status
      { provider-id: provider-id }
      {
        licenses-verified: u0,
        certifications-verified: u0,
        training-verified: u0,
        malpractice-checked: false,
        file-complete: false,
        approval-status: "incomplete",
        approved-by: none,
        approved-at: none
      }
    )
    
    (var-set provider-nonce provider-id)
    (ok provider-id)
  )
)

;; Verify Medical License
(define-public (verify-license (provider-id uint) (state (string-ascii 2)) (license-number (string-ascii 50)) (validity-blocks uint))
  (let
    (
      (provider-data (unwrap! (map-get? providers { provider-id: provider-id }) err-not-found))
      (license-id (+ (var-get license-nonce) u1))
      (expiry-date (+ block-height validity-blocks))
      (file-status (unwrap! (map-get? provider-file-status { provider-id: provider-id }) err-not-found))
    )
    (asserts! (> validity-blocks u0) err-invalid-params)
    
    (map-set medical-licenses
      { license-id: license-id }
      {
        provider-id: provider-id,
        state: state,
        license-number: license-number,
        issue-date: block-height,
        expiry-date: expiry-date,
        verified-by: tx-sender,
        verified-at: block-height,
        status: "active",
        verification-source: none
      }
    )
    
    (map-set provider-licenses
      { provider-id: provider-id, state: state }
      { license-id: license-id }
    )
    
    (map-set provider-file-status
      { provider-id: provider-id }
      (merge file-status { licenses-verified: (+ (get licenses-verified file-status) u1) })
    )
    
    (map-set providers
      { provider-id: provider-id }
      (merge provider-data { 
        credentials-count: (+ (get credentials-count provider-data) u1),
        last-verified: block-height
      })
    )
    
    (var-set license-nonce license-id)
    (try! (update-provider-status provider-id))
    (ok license-id)
  )
)

;; Verify Board Certification
(define-public (verify-board-certification (provider-id uint) (board-name (string-ascii 100)) (specialty (string-ascii 100)) (validity-blocks uint))
  (let
    (
      (provider-data (unwrap! (map-get? providers { provider-id: provider-id }) err-not-found))
      (certification-id (+ (var-get certification-nonce) u1))
      (expiry-date (+ block-height validity-blocks))
      (file-status (unwrap! (map-get? provider-file-status { provider-id: provider-id }) err-not-found))
    )
    (asserts! (> validity-blocks u0) err-invalid-params)
    
    (map-set board-certifications
      { certification-id: certification-id }
      {
        provider-id: provider-id,
        board-name: board-name,
        specialty: specialty,
        certification-date: block-height,
        expiry-date: expiry-date,
        verified-by: tx-sender,
        verified-at: block-height,
        status: "active",
        moc-required: true
      }
    )
    
    (map-set provider-certifications
      { provider-id: provider-id, specialty: specialty }
      { certification-id: certification-id }
    )
    
    (map-set provider-file-status
      { provider-id: provider-id }
      (merge file-status { certifications-verified: (+ (get certifications-verified file-status) u1) })
    )
    
    (map-set providers
      { provider-id: provider-id }
      (merge provider-data { 
        credentials-count: (+ (get credentials-count provider-data) u1),
        last-verified: block-height
      })
    )
    
    (var-set certification-nonce certification-id)
    (try! (update-provider-status provider-id))
    (ok certification-id)
  )
)

;; Verify Training Credentials
(define-public (verify-training (provider-id uint) (institution (string-ascii 150)) (program-type (string-ascii 50)) (specialty (string-ascii 100)) (duration-blocks uint))
  (let
    (
      (provider-data (unwrap! (map-get? providers { provider-id: provider-id }) err-not-found))
      (training-id (+ (var-get training-nonce) u1))
      (completion-date (+ block-height duration-blocks))
      (file-status (unwrap! (map-get? provider-file-status { provider-id: provider-id }) err-not-found))
    )
    
    (map-set training-records
      { training-id: training-id }
      {
        provider-id: provider-id,
        institution: institution,
        program-type: program-type,
        specialty: specialty,
        start-date: block-height,
        completion-date: completion-date,
        verified-by: tx-sender,
        verified-at: block-height,
        accredited: true
      }
    )
    
    (map-set provider-training
      { provider-id: provider-id, program-type: program-type }
      { training-id: training-id }
    )
    
    (map-set provider-file-status
      { provider-id: provider-id }
      (merge file-status { training-verified: (+ (get training-verified file-status) u1) })
    )
    
    (map-set providers
      { provider-id: provider-id }
      (merge provider-data { 
        credentials-count: (+ (get credentials-count provider-data) u1),
        last-verified: block-height
      })
    )
    
    (var-set training-nonce training-id)
    (try! (update-provider-status provider-id))
    (ok training-id)
  )
)

;; Record Malpractice Claim
(define-public (record-malpractice-claim (provider-id uint) (claim-description (string-ascii 200)) (settlement-amount uint) (resolution-status (string-ascii 50)))
  (let
    (
      (provider-data (unwrap! (map-get? providers { provider-id: provider-id }) err-not-found))
      (claim-id (+ (var-get claim-nonce) u1))
      (file-status (unwrap! (map-get? provider-file-status { provider-id: provider-id }) err-not-found))
    )
    
    (map-set malpractice-claims
      { claim-id: claim-id }
      {
        provider-id: provider-id,
        claim-description: claim-description,
        settlement-amount: settlement-amount,
        claim-date: block-height,
        resolution-status: resolution-status,
        reported-by: tx-sender,
        reported-at: block-height,
        npdb-reported: true
      }
    )
    
    (map-set provider-file-status
      { provider-id: provider-id }
      (merge file-status { malpractice-checked: true })
    )
    
    (var-set claim-nonce claim-id)
    (try! (update-provider-status provider-id))
    (ok claim-id)
  )
)

;; Register Verification Source
(define-public (register-verification-source (source-name (string-ascii 150)) (source-type (string-ascii 50)))
  (let
    (
      (source-id (+ (var-get source-nonce) u1))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set verification-sources
      { source-id: source-id }
      {
        source-name: source-name,
        source-type: source-type,
        authorized: true,
        authorized-by: tx-sender,
        authorized-at: block-height,
        verifications-completed: u0,
        average-turnaround: u0,
        reliability-score: u100
      }
    )
    
    (var-set source-nonce source-id)
    (ok source-id)
  )
)

;; Update Provider Status (internal helper)
(define-private (update-provider-status (provider-id uint))
  (let
    (
      (file-status (unwrap! (map-get? provider-file-status { provider-id: provider-id }) err-not-found))
      (provider-data (unwrap! (map-get? providers { provider-id: provider-id }) err-not-found))
      (is-complete (and 
        (>= (get licenses-verified file-status) u1)
        (>= (get certifications-verified file-status) u1)
        (>= (get training-verified file-status) u1)
        (get malpractice-checked file-status)
      ))
    )
    
    (if is-complete
      (begin
        (map-set provider-file-status
          { provider-id: provider-id }
          (merge file-status {
            file-complete: true,
            approval-status: "approved",
            approved-by: (some tx-sender),
            approved-at: (some block-height)
          })
        )
        (map-set providers
          { provider-id: provider-id }
          (merge provider-data { status: "verified" })
        )
      )
      (map-set providers
        { provider-id: provider-id }
        (merge provider-data { status: "in-progress" })
      )
    )
    (ok true)
  )
)

;; Admin Functions

;; Update Minimum Credentials Required
(define-public (update-min-credentials (new-min uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> new-min u0) err-invalid-params)
    
    (var-set min-credentials-required new-min)
    (ok true)
  )
)

;; Revoke License
(define-public (revoke-license (license-id uint) (reason (string-ascii 100)))
  (let
    (
      (license-data (unwrap! (map-get? medical-licenses { license-id: license-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set medical-licenses
      { license-id: license-id }
      (merge license-data { status: "revoked" })
    )
    (ok true)
  )
)

;; Revoke Certification
(define-public (revoke-certification (certification-id uint))
  (let
    (
      (cert-data (unwrap! (map-get? board-certifications { certification-id: certification-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set board-certifications
      { certification-id: certification-id }
      (merge cert-data { status: "revoked" })
    )
    (ok true)
  )
)

;; Read-only Functions

(define-read-only (get-provider (provider-id uint))
  (map-get? providers { provider-id: provider-id })
)

(define-read-only (get-license (license-id uint))
  (map-get? medical-licenses { license-id: license-id })
)

(define-read-only (get-certification (certification-id uint))
  (map-get? board-certifications { certification-id: certification-id })
)

(define-read-only (get-training (training-id uint))
  (map-get? training-records { training-id: training-id })
)

(define-read-only (get-malpractice-claim (claim-id uint))
  (map-get? malpractice-claims { claim-id: claim-id })
)

(define-read-only (get-verification-source (source-id uint))
  (map-get? verification-sources { source-id: source-id })
)

(define-read-only (get-provider-file-status (provider-id uint))
  (map-get? provider-file-status { provider-id: provider-id })
)

(define-read-only (get-provider-license (provider-id uint) (state (string-ascii 2)))
  (map-get? provider-licenses { provider-id: provider-id, state: state })
)

(define-read-only (get-provider-certification (provider-id uint) (specialty (string-ascii 100)))
  (map-get? provider-certifications { provider-id: provider-id, specialty: specialty })
)

(define-read-only (get-provider-training (provider-id uint) (program-type (string-ascii 50)))
  (map-get? provider-training { provider-id: provider-id, program-type: program-type })
)

(define-read-only (get-provider-count)
  (var-get provider-nonce)
)

(define-read-only (get-license-count)
  (var-get license-nonce)
)

(define-read-only (get-certification-count)
  (var-get certification-nonce)
)

(define-read-only (get-min-credentials-required)
  (var-get min-credentials-required)
)


;; title: credentialing-verifier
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

