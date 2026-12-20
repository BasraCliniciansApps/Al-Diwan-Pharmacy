package iq.aldiwan.pharmacy;

import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Rect;
import android.util.Base64;
import com.getcapacitor.JSArray;
import com.getcapacitor.JSObject;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;
import com.google.mlkit.vision.common.InputImage;
import com.google.mlkit.vision.text.Text;
import com.google.mlkit.vision.text.TextRecognition;
import com.google.mlkit.vision.text.TextRecognizer;
import com.google.mlkit.vision.text.latin.TextRecognizerOptions;

/** قراءة النصوص من صورة فاتورة (Google ML Kit، على الجهاز ومجاناً): نرجع كل كلمة مع مستطيلها ليحلل التطبيق الجدول بنفسه. */
@CapacitorPlugin(name = "DiwanOcr")
public class DiwanOcrPlugin extends Plugin {
    private TextRecognizer rec;

    @PluginMethod
    public void recognize(final PluginCall call) {
        String b64 = call.getString("image");
        if (b64 == null || b64.isEmpty()) { call.reject("لا توجد صورة"); return; }
        int comma = b64.indexOf(',');
        if (b64.startsWith("data:") && comma > 0) b64 = b64.substring(comma + 1);
        final Bitmap bmp;
        try {
            byte[] bytes = Base64.decode(b64, Base64.DEFAULT);
            bmp = BitmapFactory.decodeByteArray(bytes, 0, bytes.length);
        } catch (Exception e) { call.reject("تعذّر فتح الصورة"); return; }
        if (bmp == null) { call.reject("تعذّر فتح الصورة"); return; }
        if (rec == null) rec = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS);
        final int w = bmp.getWidth(), h = bmp.getHeight();
        rec.process(InputImage.fromBitmap(bmp, 0))
            .addOnSuccessListener(text -> {
                JSArray words = new JSArray();
                for (Text.TextBlock b : text.getTextBlocks()) {
                    for (Text.Line l : b.getLines()) {
                        for (Text.Element e : l.getElements()) {
                            Rect r = e.getBoundingBox();
                            if (r == null) continue;
                            JSObject o = new JSObject();
                            o.put("t", e.getText());
                            o.put("l", r.left); o.put("t0", r.top); o.put("r", r.right); o.put("b", r.bottom);
                            words.put(o);
                        }
                    }
                }
                JSObject res = new JSObject();
                res.put("words", words); res.put("w", w); res.put("h", h);
                call.resolve(res);
            })
            .addOnFailureListener(e -> call.reject("فشلت قراءة النص: " + e.getMessage()));
    }
}
