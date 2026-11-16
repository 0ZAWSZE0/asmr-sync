if(NOT DEFINED CONFIG)
  set(CONFIG Debug)
endif()
if(NOT DEFINED RUST_DIR OR NOT DEFINED RUST_TARGET_DIR OR NOT DEFINED CARGO_EXECUTABLE)
  message(FATAL_ERROR "Rust build configuration is incomplete")
endif()

set(CARGO_ARGUMENTS build --manifest-path "${RUST_DIR}/Cargo.toml" --locked)
if(NOT CONFIG STREQUAL "Debug")
  list(APPEND CARGO_ARGUMENTS --release)
endif()

execute_process(
  COMMAND "${CMAKE_COMMAND}" -E env
    "CARGO_TARGET_DIR=${RUST_TARGET_DIR}"
    "${CARGO_EXECUTABLE}" ${CARGO_ARGUMENTS}
  RESULT_VARIABLE CARGO_RESULT
)
if(NOT CARGO_RESULT EQUAL 0)
  message(FATAL_ERROR "Rust build failed for configuration ${CONFIG}")
endif()
