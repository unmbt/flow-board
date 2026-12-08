///|
pub fn build_health(runtime_name : String) -> @contract.HealthResp {
  { ok: true, service: "flow-board", runtime: runtime_name, version: "0.1.0", }
}
