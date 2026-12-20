//! Resolve the font once per settings change. The image drawing block retains
//! the same attributes that measured its labels, even after a config reload.

use objc2::{rc::Retained, runtime::AnyObject};
use objc2_app_kit::{NSFont, NSFontAttributeName, NSStringDrawing};
use objc2_foundation::{NSDictionary, NSPoint, NSString};

use crate::config::MenuBarFont;

#[derive(Clone, Default)]
pub(super) struct LabelStyle {
    pub config: MenuBarFont,
    attributes: Option<Retained<NSDictionary<NSString, AnyObject>>>,
}

impl LabelStyle {
    pub fn new(config: &MenuBarFont) -> Self {
        let size = f64::from(config.size.unwrap_or(12));
        let font = match &config.name {
            Some(name) => NSFont::fontWithName_size(&NSString::from_str(name), size),
            None if config.size.is_some() => Some(NSFont::systemFontOfSize(size)),
            None => None,
        };
        let attributes = font.map(|font| {
            // SAFETY: NSFontAttributeName is an immutable AppKit constant.
            let key = unsafe { NSFontAttributeName };
            NSDictionary::<NSString, AnyObject>::from_slices(&[key], &[font.as_ref()])
        });
        Self {
            config: config.clone(),
            attributes,
        }
    }

    pub fn width(&self, label: &NSString) -> f64 {
        // SAFETY: The only attribute is an NSFont under NSFontAttributeName.
        unsafe { label.sizeWithAttributes(self.attributes.as_deref()) }
            .width
            .ceil()
    }

    pub fn draw(&self, label: &NSString, x: f64) {
        let attrs = self.attributes.as_deref();
        // SAFETY: The NSImage drawing handler provides the graphics context;
        // the attributes are the same typed dictionary used for measurement.
        unsafe {
            let y = match attrs {
                Some(_) => (16.0 - label.sizeWithAttributes(attrs).height) / 2.0,
                None => 0.5,
            };
            label.drawAtPoint_withAttributes(NSPoint::new(x, y), attrs);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn unavailable_fonts_keep_the_default_measurement() {
        let missing = LabelStyle::new(&MenuBarFont {
            name: Some("Spaceman-Nonexistent-Font".into()),
            size: Some(16),
        });
        assert!(missing.attributes.is_none());
        let label = NSString::from_str("10");
        assert_eq!(missing.width(&label), LabelStyle::default().width(&label));
    }

    #[test]
    fn monospaced_workspace_labels_have_equal_widths() {
        let style = LabelStyle::new(&MenuBarFont {
            name: Some("Menlo-Regular".into()),
            size: Some(12),
        });
        assert!(style.attributes.is_some());
        let width = style.width(&NSString::from_str("A"));
        for label in ["S", "D", "F", "G", "1"] {
            assert_eq!(style.width(&NSString::from_str(label)), width);
        }
        assert!(style.width(&NSString::from_str("10")) > width);
    }
}
