//! Lens indexing and retrieval, shared by the user service, evaluation programs and integration
//! tests.

pub mod config;
pub mod engine;
pub mod lexical;
pub mod query;
pub mod ranking;
pub mod recent;
pub mod secret;
pub mod sources;
pub mod store;
pub mod worker;
pub use config::data_dir;
