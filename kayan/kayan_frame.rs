//! KAYAN DESK: a thin gold frame around the customer's screen while a technician sees it,
//! so the customer always knows a session is on, even when the session panel is folded away.
//! The frame is click-through and never takes focus.

static ACTIVE: std::sync::OnceLock<fn() -> bool> = std::sync::OnceLock::new();

/// Starts the frame thread once; `active` says whether a technician sees the screen right now.
pub fn start(active: fn() -> bool) {
    if ACTIVE.set(active).is_ok() {
        std::thread::spawn(|| unsafe { imp::run() });
    }
}

#[cfg(windows)]
mod imp {
    use std::cell::Cell;
    use std::ptr::null_mut;
    use winapi::shared::minwindef::{LPARAM, LRESULT, UINT, WPARAM};
    use winapi::shared::windef::{HWND, RECT};
    use winapi::um::libloaderapi::GetModuleHandleW;
    use winapi::um::wingdi::{CombineRgn, CreateRectRgn, CreateSolidBrush, DeleteObject, RGB, RGN_DIFF};
    use winapi::um::winuser::*;

    const THICK: i32 = 4;

    thread_local! {
        static LAST: Cell<(i32, i32, i32, i32)> = Cell::new((0, 0, 0, 0));
    }

    fn wide(s: &str) -> Vec<u16> {
        s.encode_utf16().chain(Some(0)).collect()
    }

    unsafe extern "system" fn wndproc(h: HWND, msg: UINT, w: WPARAM, l: LPARAM) -> LRESULT {
        match msg {
            WM_PAINT => {
                let mut ps: PAINTSTRUCT = std::mem::zeroed();
                let dc = BeginPaint(h, &mut ps);
                let mut rc: RECT = std::mem::zeroed();
                GetClientRect(h, &mut rc);
                let brush = CreateSolidBrush(RGB(0xE2, 0xB8, 0x57));
                FillRect(dc, &rc, brush);
                DeleteObject(brush as _);
                EndPaint(h, &ps);
                0
            }
            WM_TIMER => {
                place(h);
                0
            }
            WM_NCHITTEST => HTTRANSPARENT as LRESULT,
            _ => DefWindowProcW(h, msg, w, l),
        }
    }

    unsafe fn place(h: HWND) {
        let on = super::ACTIVE.get().map(|f| f()).unwrap_or(false);
        if !on {
            ShowWindow(h, SW_HIDE);
            return;
        }
        let x = GetSystemMetrics(SM_XVIRTUALSCREEN);
        let y = GetSystemMetrics(SM_YVIRTUALSCREEN);
        let cx = GetSystemMetrics(SM_CXVIRTUALSCREEN);
        let cy = GetSystemMetrics(SM_CYVIRTUALSCREEN);
        SetWindowPos(h, HWND_TOPMOST, x, y, cx, cy, SWP_NOACTIVATE | SWP_SHOWWINDOW);
        if LAST.with(|c| c.get()) != (x, y, cx, cy) {
            LAST.with(|c| c.set((x, y, cx, cy)));
            let outer = CreateRectRgn(0, 0, cx, cy);
            let inner = CreateRectRgn(THICK, THICK, cx - THICK, cy - THICK);
            CombineRgn(outer, outer, inner, RGN_DIFF);
            DeleteObject(inner as _);
            SetWindowRgn(h, outer, 1);
        }
    }

    pub unsafe fn run() {
        let class = wide("KayanDeskSessionFrame");
        let hinst = GetModuleHandleW(null_mut());
        let wc = WNDCLASSW {
            style: 0,
            lpfnWndProc: Some(wndproc),
            cbClsExtra: 0,
            cbWndExtra: 0,
            hInstance: hinst,
            hIcon: null_mut(),
            hCursor: null_mut(),
            hbrBackground: null_mut(),
            lpszMenuName: null_mut(),
            lpszClassName: class.as_ptr(),
        };
        RegisterClassW(&wc);
        let h = CreateWindowExW(
            WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_TRANSPARENT | WS_EX_LAYERED | WS_EX_NOACTIVATE,
            class.as_ptr(),
            null_mut(),
            WS_POPUP,
            0,
            0,
            1,
            1,
            null_mut(),
            null_mut(),
            hinst,
            null_mut(),
        );
        if h.is_null() {
            return;
        }
        SetLayeredWindowAttributes(h, 0, 235, LWA_ALPHA);
        SetTimer(h, 1, 1000, None);
        let mut msg: MSG = std::mem::zeroed();
        while GetMessageW(&mut msg, null_mut(), 0, 0) > 0 {
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
    }
}

#[cfg(not(windows))]
mod imp {
    pub unsafe fn run() {}
}
