#![recursion_limit = "256"]

//! Rust-Kern von Simul (vorlaeufiger Name).
//!
//! `core` enthaelt die Fachlogik auf Basis des matrix-rust-sdk.
//! `api` ist die schmale Schnittstelle, die flutter_rust_bridge nach Dart exportiert.

pub mod api;
pub mod core;
mod frb_generated;
mod slots;
