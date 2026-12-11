// SPDX-FileCopyrightText: 2026 Axion Co.
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The only `unsafe` code in XlinOS's Rust: three small calls into the C library.
//!
//! * who is on the other end of the socket (`SO_PEERCRED`, answered by the kernel);
//! * the connection systemd handed us on standard input;
//! * a PAM authentication with a password we hold in memory.
//!
//! Each `unsafe` block says why it is sound. The password is wiped from memory afterwards.

use std::ffi::{c_char, c_int, c_void, CString};
use std::os::fd::FromRawFd;
use std::os::unix::net::UnixStream;
use std::ptr;

const PAM_SUCCESS: c_int = 0;
const PAM_BUF_ERR: c_int = 5;
const PAM_CONV_ERR: c_int = 19;
const PAM_PROMPT_ECHO_OFF: c_int = 1;
const PAM_PROMPT_ECHO_ON: c_int = 2;
const PAM_ERROR_MSG: c_int = 3;
const PAM_TEXT_INFO: c_int = 4;
/// More messages than this in one PAM conversation is not something our PAM stacks produce.
const MAX_PAM_MESSAGES: c_int = 8;

const SOL_SOCKET: c_int = 1;
const SO_PEERCRED: c_int = 17;

#[repr(C)]
struct PamMessage {
    msg_style: c_int,
    msg: *const c_char,
}

#[repr(C)]
struct PamResponse {
    resp: *mut c_char,
    resp_retcode: c_int,
}

type ConvFn =
    extern "C" fn(c_int, *mut *const PamMessage, *mut *mut PamResponse, *mut c_void) -> c_int;

#[repr(C)]
struct PamConv {
    conv: Option<ConvFn>,
    appdata_ptr: *mut c_void,
}

#[repr(C)]
#[derive(Default)]
struct Ucred {
    pid: i32,
    uid: u32,
    gid: u32,
}

extern "C" {
    fn pam_start(
        service: *const c_char,
        user: *const c_char,
        conv: *const PamConv,
        handle: *mut *mut c_void,
    ) -> c_int;
    fn pam_authenticate(handle: *mut c_void, flags: c_int) -> c_int;
    fn pam_acct_mgmt(handle: *mut c_void, flags: c_int) -> c_int;
    fn pam_end(handle: *mut c_void, status: c_int) -> c_int;
    fn calloc(count: usize, size: usize) -> *mut c_void;
    fn strdup(text: *const c_char) -> *mut c_char;
    fn free(pointer: *mut c_void);
    fn getsockopt(
        fd: c_int,
        level: c_int,
        name: c_int,
        value: *mut c_void,
        length: *mut u32,
    ) -> c_int;
}

/// The connection systemd passed to this service (`Accept=yes`): standard input is the socket.
/// Fails unless standard input really is a Unix socket, so the helper cannot be run from a terminal.
pub fn connection() -> Result<(UnixStream, u32), String> {
    // SAFETY: file descriptor 0 is open for the whole life of the process and is not owned by any other
    // Rust object here; the stream takes it over and nothing else reads standard input.
    let stream = unsafe { UnixStream::from_raw_fd(0) };
    let mut cred = Ucred::default();
    let mut length = std::mem::size_of::<Ucred>() as u32;
    // SAFETY: `cred` and `length` are live, correctly sized, writable objects for the whole call, and
    // SO_PEERCRED writes at most `length` bytes into `cred`.
    let rc = unsafe {
        getsockopt(
            0,
            SOL_SOCKET,
            SO_PEERCRED,
            ptr::addr_of_mut!(cred).cast::<c_void>(),
            &mut length,
        )
    };
    if rc != 0 || length as usize != std::mem::size_of::<Ucred>() {
        // Dropping the stream closes descriptor 0; harmless, because the process exits right after.
        return Err("standard input is not a Unix socket with peer credentials".to_string());
    }
    Ok((stream, cred.uid))
}

/// The PAM conversation: every password prompt is answered with the password in `appdata`, everything
/// else with nothing. Allocation follows the PAM contract (C `calloc`/`strdup`; PAM frees the answers).
extern "C" fn converse(
    count: c_int,
    messages: *mut *const PamMessage,
    responses: *mut *mut PamResponse,
    appdata: *mut c_void,
) -> c_int {
    if count <= 0 || count > MAX_PAM_MESSAGES || messages.is_null() || responses.is_null() {
        return PAM_CONV_ERR;
    }
    let n = count as usize;
    // SAFETY: allocating `n` zeroed answer records, as PAM requires; checked for null below.
    let answers = unsafe { calloc(n, std::mem::size_of::<PamResponse>()) }.cast::<PamResponse>();
    if answers.is_null() {
        return PAM_BUF_ERR;
    }
    let release = |upto: usize| {
        for i in 0..upto {
            // SAFETY: records 0..upto were initialised by calloc and filled only by `strdup` below.
            unsafe {
                let answer = &mut *answers.add(i);
                if !answer.resp.is_null() {
                    free(answer.resp.cast::<c_void>());
                }
            }
        }
        // SAFETY: `answers` came from `calloc` and has not been handed to PAM on this path.
        unsafe { free(answers.cast::<c_void>()) };
    };
    for i in 0..n {
        // SAFETY: PAM passes `count` valid pointers to messages.
        let style = unsafe { (**messages.add(i)).msg_style };
        match style {
            PAM_PROMPT_ECHO_OFF | PAM_PROMPT_ECHO_ON => {
                // SAFETY: `appdata` is the NUL-terminated password we gave to `pam_start`; `strdup` copies it.
                let copy = unsafe { strdup(appdata.cast::<c_char>()) };
                if copy.is_null() {
                    release(i);
                    return PAM_BUF_ERR;
                }
                // SAFETY: `i < n`, inside the block allocated above.
                unsafe { (*answers.add(i)).resp = copy };
            }
            PAM_ERROR_MSG | PAM_TEXT_INFO => {}
            _ => {
                release(i);
                return PAM_CONV_ERR;
            }
        }
    }
    // SAFETY: `responses` is a valid out-pointer supplied by PAM; PAM takes ownership of `answers`.
    unsafe { *responses = answers };
    PAM_SUCCESS
}

/// Checks `password` for `account` with the PAM service `service`. `Ok(())` only when both
/// authentication and account management succeed. Any other result is a denial; the code is for the log.
pub fn authenticate(service: &str, account: &str, password: Vec<u8>) -> Result<(), i32> {
    let (Ok(service), Ok(account), Ok(secret)) = (
        CString::new(service),
        CString::new(account),
        CString::new(password),
    ) else {
        return Err(-1);
    };
    let conversation = PamConv {
        conv: Some(converse),
        appdata_ptr: secret.as_ptr().cast_mut().cast::<c_void>(),
    };
    let mut handle: *mut c_void = ptr::null_mut();
    // SAFETY: the strings are NUL-terminated and outlive the call; PAM copies the conversation structure.
    let mut rc = unsafe {
        pam_start(
            service.as_ptr(),
            account.as_ptr(),
            &conversation,
            &mut handle,
        )
    };
    if rc != PAM_SUCCESS {
        wipe(secret);
        return Err(rc);
    }
    // SAFETY: `handle` was returned by a successful `pam_start`; `secret` is alive during both calls.
    unsafe {
        rc = pam_authenticate(handle, 0);
        if rc == PAM_SUCCESS {
            rc = pam_acct_mgmt(handle, 0);
        }
        pam_end(handle, rc);
    }
    wipe(secret);
    if rc == PAM_SUCCESS {
        Ok(())
    } else {
        Err(rc)
    }
}

/// Overwrites the password bytes in memory. Volatile writes keep the compiler from removing this.
fn wipe(secret: CString) {
    let mut bytes = secret.into_bytes_with_nul();
    for b in bytes.iter_mut() {
        // SAFETY: `b` is a valid, aligned, exclusive reference into `bytes`.
        unsafe { ptr::write_volatile(b, 0) };
    }
    std::hint::black_box(&bytes);
}
