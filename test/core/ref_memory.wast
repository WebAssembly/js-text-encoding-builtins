;; Memory references (memref / nullmemref / ref.memory)

(module
  (memory $m0 1)
  (memory $m1 i64 1)

  (global $g0 (mut memref) (ref.null mem))
  (global $g1 (mut memref) (ref.null mem))
  (global $gnull memref (ref.null mem))
  (global $gnomem nullmemref (ref.null nomem))

  (table $t 4 memref)

  (func $init
    (global.set $g0 (ref.memory $m0))
    (global.set $g1 (ref.memory $m1))
    (table.set $t (i32.const 0) (ref.memory $m0))
    (table.set $t (i32.const 1) (ref.memory $m1))
  )
  (start $init)

  (func (export "get0") (result (ref mem))
    (ref.memory $m0)
  )
  (func (export "get1") (result (ref mem))
    (ref.memory $m1)
  )
  (func (export "get_g0") (result memref)
    (global.get $g0)
  )
  (func (export "get_g1") (result memref)
    (global.get $g1)
  )
  (func (export "get_null") (result memref)
    (global.get $gnull)
  )
  (func (export "get_nomem") (result memref)
    (global.get $gnomem)
  )
  (func (export "get_table") (param $i i32) (result memref)
    (table.get $t (local.get $i))
  )

  (func (export "is_null_m0") (result i32)
    (ref.is_null (ref.memory $m0))
  )
  (func (export "is_null_null") (result i32)
    (ref.is_null (ref.null mem))
  )
  (func (export "is_null_nomem") (result i32)
    (ref.is_null (ref.null nomem))
  )

  (func (export "as_non_null_m0") (result (ref mem))
    (ref.as_non_null (global.get $g1))
  )
  (func (export "as_non_null_null") (result (ref mem))
    (ref.as_non_null (ref.null mem))
  )

  (func (export "test_mem") (param $r memref) (result i32)
    (ref.test (ref mem) (local.get $r))
  )
  (func (export "test_null_mem") (param $r memref) (result i32)
    (ref.test (ref null mem) (local.get $r))
  )
  (func (export "test_nomem") (param $r memref) (result i32)
    (ref.test (ref nomem) (local.get $r))
  )
  (func (export "test_null_nomem") (param $r memref) (result i32)
    (ref.test (ref null nomem) (local.get $r))
  )

  (func (export "cast_mem") (param $r memref) (result (ref mem))
    (ref.cast (ref mem) (local.get $r))
  )
  (func (export "cast_null_nomem") (param $r memref) (result nullmemref)
    (ref.cast nullmemref (local.get $r))
  )

  (func (export "br_on_null") (param $r memref) (result i32)
    (block $null
      (drop (br_on_null $null (local.get $r)))
      (return (i32.const 1))
    )
    (i32.const 0)
  )
  (func (export "br_on_non_null") (param $r memref) (result i32)
    (block $non_null (result (ref mem))
      (br_on_non_null $non_null (local.get $r))
      (return (i32.const 0))
    )
    (drop)
    (i32.const 1)
  )
)

(assert_return (invoke "get0") (ref.mem))
(assert_return (invoke "get1") (ref.mem))
(assert_return (invoke "get_g0") (ref.mem))
(assert_return (invoke "get_g1") (ref.mem))
(assert_return (invoke "get_null") (ref.null mem))
(assert_return (invoke "get_null") (ref.null nomem))
(assert_return (invoke "get_nomem") (ref.null mem))
(assert_return (invoke "get_table" (i32.const 0)) (ref.mem))
(assert_return (invoke "get_table" (i32.const 1)) (ref.mem))
(assert_return (invoke "get_table" (i32.const 2)) (ref.null mem))

(assert_return (invoke "is_null_m0") (i32.const 0))
(assert_return (invoke "is_null_null") (i32.const 1))
(assert_return (invoke "is_null_nomem") (i32.const 1))

(assert_return (invoke "as_non_null_m0") (ref.mem))
(assert_trap (invoke "as_non_null_null") "null reference")

(assert_return (invoke "test_mem" (ref.null mem)) (i32.const 0))
(assert_return (invoke "test_null_mem" (ref.null mem)) (i32.const 1))
(assert_return (invoke "test_nomem" (ref.null mem)) (i32.const 0))
(assert_return (invoke "test_null_nomem" (ref.null mem)) (i32.const 1))

(assert_trap (invoke "cast_mem" (ref.null mem)) "cast failure")
(assert_return (invoke "cast_null_nomem" (ref.null mem)) (ref.null nomem))

(assert_return (invoke "br_on_null" (ref.null mem)) (i32.const 0))
(assert_return (invoke "br_on_non_null" (ref.null mem)) (i32.const 0))

;; Cross-module passing of memref
(module $producer
  (memory 1)
  (func (export "mem") (result (ref mem)) (ref.memory 0))
)
(register "producer" $producer)

(module
  (import "producer" "mem" (func $get_mem (result (ref mem))))
  (func (export "check") (result i32)
    (ref.test (ref mem) (call $get_mem))
  )
  (func (export "cast_fail") (result nullmemref)
    (ref.cast nullmemref (call $get_mem))
  )
)
(assert_return (invoke "check") (i32.const 1))
(assert_trap (invoke "cast_fail") "cast failure")

;; Invalid cases

(assert_invalid
  (module
    (func (result (ref mem)) (ref.memory 0))
  )
  "unknown memory"
)

(assert_invalid
  (module
    (memory 1)
    (func (result (ref mem)) (ref.memory 1))
  )
  "unknown memory"
)

(assert_invalid
  (module
    (memory 1)
    (func (result anyref) (ref.memory 0))
  )
  "type mismatch"
)

(assert_invalid
  (module
    (memory 1)
    (func (result funcref) (ref.memory 0))
  )
  "type mismatch"
)

(assert_invalid
  (module
    (memory 1)
    (func (result externref) (ref.memory 0))
  )
  "type mismatch"
)

(assert_invalid
  (module
    (memory 1)
    (func (result exnref) (ref.memory 0))
  )
  "type mismatch"
)

(assert_invalid
  (module
    (memory 1)
    (func (result i32) (ref.eq (ref.memory 0) (ref.memory 0)))
  )
  "type mismatch"
)

(assert_invalid
  (module
    (func (result (ref mem)) (ref.null mem))
  )
  "type mismatch"
)

(assert_invalid
  (module
    (func (param anyref) (result i32) (ref.test (ref mem) (local.get 0)))
  )
  "type mismatch"
)

(assert_invalid
  (module
    (memory 1)
    (global (ref mem) (ref.memory 0))
  )
  "constant expression required"
)
