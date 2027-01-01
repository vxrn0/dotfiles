use std::io::Read;
use std::process::{Child, Command, Stdio};
use std::sync::{Arc, Mutex};
use std::thread::{self, JoinHandle};

pub const SAMPLE_RATE: u32 = tinyasr::SAMPLE_RATE;

/// Captures 16 kHz mono f32le PCM from the default PipeWire source via `pw-record`.
pub struct Recorder {
    child: Child,
    samples: Arc<Mutex<Vec<f32>>>,
    reader: Option<JoinHandle<()>>,
}

impl Recorder {
    pub fn start() -> Result<Self, String> {
        let mut child = Command::new("pw-record")
            .args([
                "--rate",
                "16000",
                "--channels",
                "1",
                "--format",
                "f32",
                "-",
            ])
            .stdin(Stdio::null())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()
            .map_err(|e| format!("failed to start pw-record: {e}"))?;

        let mut stdout = child
            .stdout
            .take()
            .ok_or_else(|| "pw-record stdout unavailable".to_string())?;

        let samples = Arc::new(Mutex::new(Vec::<f32>::with_capacity(SAMPLE_RATE as usize * 10)));

        let samples_ref = Arc::clone(&samples);
        let reader = thread::spawn(move || {
            let mut buf = [0u8; 4096];
            let mut carry = [0u8; 4];
            let mut carry_len = 0usize;
            loop {
                match stdout.read(&mut buf) {
                    Ok(0) => break,
                    Ok(n) => {
                        let mut out = Vec::with_capacity((carry_len + n) / 4);
                        let mut idx = 0usize;
                        if carry_len > 0 {
                            let need = 4 - carry_len;
                            if n < need {
                                carry[carry_len..carry_len + n].copy_from_slice(&buf[..n]);
                                carry_len += n;
                                continue;
                            }
                            carry[carry_len..4].copy_from_slice(&buf[..need]);
                            out.push(f32::from_le_bytes(carry));
                            carry_len = 0;
                            idx = need;
                        }
                        while idx + 4 <= n {
                            out.push(f32::from_le_bytes([
                                buf[idx],
                                buf[idx + 1],
                                buf[idx + 2],
                                buf[idx + 3],
                            ]));
                            idx += 4;
                        }
                        if idx < n {
                            carry_len = n - idx;
                            carry[..carry_len].copy_from_slice(&buf[idx..n]);
                        }
                        if !out.is_empty() {
                            if let Ok(mut guard) = samples_ref.lock() {
                                guard.extend_from_slice(&out);
                            }
                        }
                    }
                    Err(e) if e.kind() == std::io::ErrorKind::Interrupted => continue,
                    Err(_) => break,
                }
            }
        });

        Ok(Self {
            child,
            samples,
            reader: Some(reader),
        })
    }

    pub fn stop(mut self) -> Vec<f32> {
        unsafe {
            libc::kill(self.child.id() as libc::pid_t, libc::SIGTERM);
        }
        let _ = self.child.wait();
        if let Some(handle) = self.reader.take() {
            let _ = handle.join();
        }
        match self.samples.lock() {
            Ok(mut guard) => std::mem::take(&mut *guard),
            Err(poisoned) => std::mem::take(&mut *poisoned.into_inner()),
        }
    }

    pub fn cancel(self) {
        drop(self.stop());
    }
}
