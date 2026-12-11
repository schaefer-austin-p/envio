//! The desktop interface size (#523) scales the px and pt sizes a mail
//! sets; Qt's own sizes follow the reader's default font by themselves.

use envio_mime::{RenderOptions, sanitize_html};

fn clean(html: &str, percent: u32) -> String {
    let options = RenderOptions {
        font_scale_percent: percent,
        ..RenderOptions::default()
    };
    sanitize_html(html, &options).html
}

#[test]
fn px_and_pt_sizes_follow_the_scale() {
    assert_eq!(
        clean(r#"<p style="font-size:12px">t</p>"#, 150),
        r#"<p style="font-size:18px">t</p>"#
    );
    assert_eq!(
        clean(r#"<p style="color:red;font-size:12pt">t</p>"#, 125),
        r#"<p style="color:red;font-size:20px">t</p>"#
    );
    assert_eq!(
        clean(r#"<span style="font-size:13px">t</span>"#, 115),
        r#"<span style="font-size:15px">t</span>"#
    );
}

#[test]
fn a_cap_is_applied_before_the_scale() {
    let options = RenderOptions {
        font_scale_percent: 150,
        max_font_px: 26,
        ..RenderOptions::default()
    };
    assert_eq!(
        sanitize_html(r#"<p style="font-size:60px">t</p>"#, &options).html,
        r#"<p style="font-size:39px">t</p>"#
    );
}

#[test]
fn keywords_and_unscaled_sizes_stay() {
    for percent in [0, 100] {
        let html = r#"<p style="font-size:12px">t</p>"#;
        assert_eq!(clean(html, percent), html);
    }
    let html = r#"<h1 style="font-size:x-large">t</h1>"#;
    assert_eq!(clean(html, 150), html);
    assert_eq!(clean("<h2>t</h2>", 150), "<h2>t</h2>");
}
