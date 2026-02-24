;; title: mock-everything-integration-avoidance-index
;; version: 1.0.0
;; summary: Measures integration testing avoidance through excessive mocking
;; description: This contract tracks and scores test suites based on their mocking patterns,
;;              identifying tests that mock away actual business logic and integration points.

;; Error codes
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-SUITE-NOT-FOUND (err u201))
(define-constant ERR-MOCK-PATTERN-NOT-FOUND (err u202))
(define-constant ERR-INVALID-PERCENTAGE (err u203))
(define-constant ERR-SUITE-ALREADY-EXISTS (err u204))
(define-constant ERR-INVALID-INPUT (err u205))
(define-constant ERR-CALCULATION-ERROR (err u206))

;; Constants for mocking thresholds
(define-constant HIGH-MOCK-THRESHOLD u80)
(define-constant MEDIUM-MOCK-THRESHOLD u50)
(define-constant LOW-MOCK-THRESHOLD u20)
(define-constant MAX-PERCENTAGE u100)

;; Severity levels for integration avoidance
(define-constant SEVERITY-CRITICAL u4)
(define-constant SEVERITY-HIGH u3)
(define-constant SEVERITY-MEDIUM u2)
(define-constant SEVERITY-LOW u1)

;; Data variables
(define-data-var suite-counter uint u0)
(define-data-var mock-pattern-counter uint u0)
(define-data-var contract-admin principal tx-sender)

;; Test Suite data structure for mock analysis
(define-map mock-test-suites
  { suite-id: uint }
  {
    owner: principal,
    project-name: (string-ascii 64),
    total-dependencies: uint,
    mocked-dependencies: uint,
    real-integrations: uint,
    description: (string-ascii 256),
    created-at: uint,
    active: bool
  }
)

;; Mock pattern records
(define-map mock-patterns
  { pattern-id: uint }
  {
    suite-id: uint,
    dependency-name: (string-ascii 64),
    mock-type: (string-ascii 32),
    is-full-mock: bool,
    complexity-score: uint,
    recorded-by: principal,
    timestamp: uint
  }
)

;; Integration avoidance metrics
(define-map avoidance-metrics
  { suite-id: uint }
  {
    avoidance-index: uint,
    mock-percentage: uint,
    integration-percentage: uint,
    severity-level: uint,
    last-calculated: uint
  }
)

;; Mock category tracking
(define-map mock-categories
  { suite-id: uint, category: (string-ascii 32) }
  {
    count: uint,
    total-complexity: uint
  }
)

;; User suite tracking
(define-map user-mock-suites
  { owner: principal, suite-id: uint }
  { active: bool }
)

;; Public Functions

;; Register a new test suite for mock analysis
(define-public (register-mock-suite 
    (project-name (string-ascii 64)) 
    (total-dependencies uint)
    (description (string-ascii 256))
  )
  (let
    (
      (new-suite-id (+ (var-get suite-counter) u1))
      (caller tx-sender)
    )
    (asserts! (> (len project-name) u0) ERR-INVALID-INPUT)
    (asserts! (> total-dependencies u0) ERR-INVALID-INPUT)
    
    (map-set mock-test-suites
      { suite-id: new-suite-id }
      {
        owner: caller,
        project-name: project-name,
        total-dependencies: total-dependencies,
        mocked-dependencies: u0,
        real-integrations: u0,
        description: description,
        created-at: stacks-block-height,
        active: true
      }
    )
    
    (map-set user-mock-suites
      { owner: caller, suite-id: new-suite-id }
      { active: true }
    )
    
    (map-set avoidance-metrics
      { suite-id: new-suite-id }
      {
        avoidance-index: u0,
        mock-percentage: u0,
        integration-percentage: u0,
        severity-level: u0,
        last-calculated: stacks-block-height
      }
    )
    
    (var-set suite-counter new-suite-id)
    (ok new-suite-id)
  )
)

;; Record a mock pattern in the test suite
(define-public (record-mock-pattern
    (suite-id uint)
    (dependency-name (string-ascii 64))
    (mock-type (string-ascii 32))
    (is-full-mock bool)
    (complexity-score uint)
  )
  (let
    (
      (suite (unwrap! (map-get? mock-test-suites { suite-id: suite-id }) ERR-SUITE-NOT-FOUND))
      (new-pattern-id (+ (var-get mock-pattern-counter) u1))
      (caller tx-sender)
    )
    (asserts! (is-eq caller (get owner suite)) ERR-NOT-AUTHORIZED)
    (asserts! (get active suite) ERR-SUITE-NOT-FOUND)
    (asserts! (> (len dependency-name) u0) ERR-INVALID-INPUT)
    (asserts! (<= complexity-score u100) ERR-INVALID-INPUT)
    
    ;; Record the mock pattern
    (map-set mock-patterns
      { pattern-id: new-pattern-id }
      {
        suite-id: suite-id,
        dependency-name: dependency-name,
        mock-type: mock-type,
        is-full-mock: is-full-mock,
        complexity-score: complexity-score,
        recorded-by: caller,
        timestamp: stacks-block-height
      }
    )
    
    ;; Update suite mock count
    (map-set mock-test-suites
      { suite-id: suite-id }
      (merge suite {
        mocked-dependencies: (+ (get mocked-dependencies suite) u1)
      })
    )
    
    ;; Update category tracking
    (begin
      (unwrap-panic (update-mock-category suite-id mock-type complexity-score))
      (var-set mock-pattern-counter new-pattern-id)
      (ok new-pattern-id)
    )
  )
)

;; Record a real integration (non-mocked dependency)
(define-public (record-real-integration (suite-id uint))
  (let
    (
      (suite (unwrap! (map-get? mock-test-suites { suite-id: suite-id }) ERR-SUITE-NOT-FOUND))
      (caller tx-sender)
    )
    (asserts! (is-eq caller (get owner suite)) ERR-NOT-AUTHORIZED)
    (asserts! (get active suite) ERR-SUITE-NOT-FOUND)
    
    (map-set mock-test-suites
      { suite-id: suite-id }
      (merge suite {
        real-integrations: (+ (get real-integrations suite) u1)
      })
    )
    (ok true)
  )
)

;; Calculate the integration avoidance index
(define-public (calculate-avoidance-index (suite-id uint))
  (let
    (
      (suite (unwrap! (map-get? mock-test-suites { suite-id: suite-id }) ERR-SUITE-NOT-FOUND))
      (total-deps (get total-dependencies suite))
      (mocked-deps (get mocked-dependencies suite))
      (real-integrations (get real-integrations suite))
    )
    (asserts! (> total-deps u0) ERR-CALCULATION-ERROR)
    
    (let
      (
        (mock-pct (/ (* mocked-deps u100) total-deps))
        (integration-pct (/ (* real-integrations u100) total-deps))
        (avoidance-idx (if (> mock-pct integration-pct) 
                         (- mock-pct integration-pct)
                         u0))
        (severity (calculate-severity-level avoidance-idx))
      )
      (map-set avoidance-metrics
        { suite-id: suite-id }
        {
          avoidance-index: avoidance-idx,
          mock-percentage: mock-pct,
          integration-percentage: integration-pct,
          severity-level: severity,
          last-calculated: stacks-block-height
        }
      )
      (ok avoidance-idx)
    )
  )
)

;; Private helper to update mock category counts
(define-private (update-mock-category (suite-id uint) (category (string-ascii 32)) (complexity uint))
  (let
    (
      (existing (default-to 
        { count: u0, total-complexity: u0 }
        (map-get? mock-categories { suite-id: suite-id, category: category })
      ))
    )
    (map-set mock-categories
      { suite-id: suite-id, category: category }
      {
        count: (+ (get count existing) u1),
        total-complexity: (+ (get total-complexity existing) complexity)
      }
    )
    (ok true)
  )
)

;; Private helper to calculate severity level
(define-private (calculate-severity-level (avoidance-index uint))
  (if (>= avoidance-index HIGH-MOCK-THRESHOLD)
    SEVERITY-CRITICAL
    (if (>= avoidance-index MEDIUM-MOCK-THRESHOLD)
      SEVERITY-HIGH
      (if (>= avoidance-index LOW-MOCK-THRESHOLD)
        SEVERITY-MEDIUM
        SEVERITY-LOW
      )
    )
  )
)

;; Deactivate a suite
(define-public (deactivate-mock-suite (suite-id uint))
  (let
    (
      (suite (unwrap! (map-get? mock-test-suites { suite-id: suite-id }) ERR-SUITE-NOT-FOUND))
      (caller tx-sender)
    )
    (asserts! (is-eq caller (get owner suite)) ERR-NOT-AUTHORIZED)
    (map-set mock-test-suites
      { suite-id: suite-id }
      (merge suite { active: false })
    )
    (ok true)
  )
)

;; Read-only Functions

;; Get suite details
(define-read-only (get-mock-suite (suite-id uint))
  (ok (unwrap! (map-get? mock-test-suites { suite-id: suite-id }) ERR-SUITE-NOT-FOUND))
)

;; Get avoidance metrics
(define-read-only (get-avoidance-metrics (suite-id uint))
  (ok (unwrap! (map-get? avoidance-metrics { suite-id: suite-id }) ERR-SUITE-NOT-FOUND))
)

;; Get mock pattern details
(define-read-only (get-mock-pattern (pattern-id uint))
  (ok (unwrap! (map-get? mock-patterns { pattern-id: pattern-id }) ERR-MOCK-PATTERN-NOT-FOUND))
)

;; Get category statistics
(define-read-only (get-category-stats (suite-id uint) (category (string-ascii 32)))
  (ok (default-to 
    { count: u0, total-complexity: u0 }
    (map-get? mock-categories { suite-id: suite-id, category: category })
  ))
)

;; Check if suite has healthy integration testing
(define-read-only (is-healthy-integration (suite-id uint))
  (match (map-get? avoidance-metrics { suite-id: suite-id })
    metrics (ok (< (get avoidance-index metrics) MEDIUM-MOCK-THRESHOLD))
    (ok false)
  )
)

;; Get integration health score (0-100, higher is better)
(define-read-only (get-integration-health-score (suite-id uint))
  (let
    (
      (metrics (unwrap! (map-get? avoidance-metrics { suite-id: suite-id }) ERR-SUITE-NOT-FOUND))
      (avoidance-idx (get avoidance-index metrics))
    )
    (ok (if (>= avoidance-idx u100) u0 (- u100 avoidance-idx)))
  )
)

;; Check if a suite belongs to a user
(define-read-only (is-mock-suite-owner (suite-id uint) (user principal))
  (match (map-get? mock-test-suites { suite-id: suite-id })
    suite (ok (is-eq (get owner suite) user))
    (ok false)
  )
)

;; Get total number of suites
(define-read-only (get-total-mock-suites)
  (ok (var-get suite-counter))
)

;; Get total number of mock patterns recorded
(define-read-only (get-total-mock-patterns)
  (ok (var-get mock-pattern-counter))
)

;; Get contract admin
(define-read-only (get-contract-admin)
  (ok (var-get contract-admin))
)

