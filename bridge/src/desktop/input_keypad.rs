//! Calculator's XAML buttons do not respond to ordinary client messages.
//! Use their native Invoke pattern, scoped to the chosen app's own subtree.
use super::Session;
use windows::{
    Win32::{
        Foundation::{POINT, RECT},
        System::{
            Com::{CLSCTX_INPROC_SERVER, CoCreateInstance},
            Variant::VARIANT,
        },
        UI::Accessibility::*,
    },
    core::Result,
};

pub(super) struct Keypad {
    automation: IUIAutomation2,
    buttons: IUIAutomationCondition,
    cache: IUIAutomationCacheRequest,
}

pub(super) struct Button {
    element: IUIAutomationElement,
    pattern: IUIAutomationInvokePattern,
    bounds: RECT,
}

fn inside(bounds: RECT, p: POINT) -> bool {
    (bounds.left..bounds.right).contains(&p.x) && (bounds.top..bounds.bottom).contains(&p.y)
}

// Localized button names are never read. The allowed automation IDs refer to
// Calculator's keypad, excluding caption, navigation and history controls.
fn keypad_id(id: &str) -> bool {
    id.strip_prefix("num")
        .and_then(|s| s.strip_suffix("Button"))
        .is_some_and(|s| s.len() == 1 && s.as_bytes()[0].is_ascii_digit())
        || matches!(
            id,
            "decimalSeparatorButton"
                | "plusButton"
                | "minusButton"
                | "multiplyButton"
                | "divideButton"
                | "equalButton"
                | "clearButton"
                | "clearEntryButton"
                | "backSpaceButton"
                | "negateButton"
                | "percentButton"
                | "invertButton"
                | "xpower2Button"
                | "squareRootButton"
                | "openParenthesisButton"
                | "closeParenthesisButton"
                | "memClear"
                | "memRecall"
                | "memPlus"
                | "memMinus"
                | "memStore"
        )
}

impl Keypad {
    pub(super) fn open() -> Result<Self> {
        // SAFETY: the capture device has initialized this apartment. All COM
        // references stay on its game thread and drop before the capture.
        unsafe {
            let automation: IUIAutomation2 =
                CoCreateInstance(&CUIAutomation8, None, CLSCTX_INPROC_SERVER)?;
            automation.SetConnectionTimeout(250)?;
            automation.SetTransactionTimeout(250)?;
            let buttons = automation.CreatePropertyCondition(
                UIA_ControlTypePropertyId,
                &VARIANT::from(UIA_ButtonControlTypeId.0),
            )?;
            let cache = automation.CreateCacheRequest()?;
            for property in [
                UIA_BoundingRectanglePropertyId,
                UIA_IsEnabledPropertyId,
                UIA_IsOffscreenPropertyId,
                UIA_ProcessIdPropertyId,
                UIA_AutomationIdPropertyId,
            ] {
                cache.AddProperty(property)?;
            }
            Ok(Self {
                automation,
                buttons,
                cache,
            })
        }
    }

    pub(super) fn at(&self, session: &Session, point: POINT) -> Result<Option<Button>> {
        // SAFETY: the Calculator executable was verified before creating this
        // object. Never hit-test the desktop or read unrelated labels/text.
        unsafe {
            let root = self.automation.ElementFromHandle(session.window.hwnd)?;
            let items =
                root.FindAllBuildCache(TreeScope_Descendants, &self.buttons, &self.cache)?;
            for i in 0..items.Length()? {
                let item = items.GetElement(i)?;
                let Ok(bounds) = item.CachedBoundingRectangle() else {
                    continue;
                };
                if !inside(bounds, point)
                    || !item.CachedIsEnabled()?.as_bool()
                    || item.CachedIsOffscreen()?.as_bool()
                {
                    continue;
                }
                let pid = item.CachedProcessId()? as u32;
                if pid != session.client.pid || !keypad_id(&item.CachedAutomationId()?.to_string())
                {
                    continue;
                }
                if let Ok(pattern) = item.GetCurrentPatternAs(UIA_InvokePatternId) {
                    return Ok(Some(Button {
                        element: item,
                        pattern,
                        bounds,
                    }));
                }
            }
        }
        Ok(None)
    }
}

impl Button {
    pub(super) fn release(self, session: &Session, point: POINT) -> bool {
        if !inside(self.bounds, point) {
            return true; // Released outside the pressed button.
        }
        // SAFETY: hold the original element through the gesture. Recheck
        // position and window identities immediately before the single Invoke.
        unsafe {
            self.element
                .CurrentBoundingRectangle()
                .is_ok_and(|b| b == self.bounds)
                && self.element.CurrentIsEnabled().is_ok_and(|b| b.as_bool())
                && session.ready()
                && self.pattern.Invoke().is_ok()
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_calculator_keypad_ids() {
        for id in ["num0Button", "num9Button", "clearButton", "equalButton"] {
            assert!(keypad_id(id));
        }
        for id in [
            "",
            "numButton",
            "num10Button",
            "Close",
            "CloseButton",
            "MinimizeButton",
            "maximizeRestoreButton",
            "ClearHistory",
            "num4ButtonClose",
        ] {
            assert!(!keypad_id(id));
        }
    }

    #[test]
    fn shared_edge_belongs_to_one_button() {
        let left = RECT {
            left: -80,
            top: 20,
            right: -40,
            bottom: 60,
        };
        let right = RECT {
            left: -40,
            right: 0,
            ..left
        };
        let p = POINT { x: -40, y: 24 };
        assert!(!inside(left, p));
        assert!(inside(right, p));
    }
}
