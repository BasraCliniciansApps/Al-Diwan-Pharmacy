package iq.aldiwan.pharmacy;

import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.hardware.usb.UsbConstants;
import android.hardware.usb.UsbDevice;
import android.hardware.usb.UsbDeviceConnection;
import android.hardware.usb.UsbEndpoint;
import android.hardware.usb.UsbInterface;
import android.hardware.usb.UsbManager;
import android.os.Build;
import android.util.Base64;
import com.getcapacitor.JSArray;
import com.getcapacitor.JSObject;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;

/** الطباعة الحرارية عبر منفذ USB (كابل OTG): بلا مكتبات خارجية، نرسل بايتات ESC/POS مباشرة إلى نقطة الإخراج. */
@CapacitorPlugin(name = "DiwanUsb")
public class DiwanUsbPlugin extends Plugin {
    private static final String ACT = "iq.aldiwan.pharmacy.USB_PERMISSION";
    private static final int CHUNK = 16384;

    private UsbManager mgr() { return (UsbManager) getContext().getSystemService(Context.USB_SERVICE); }

    /** واجهة الطابعة: الصنف 7 أولاً، وإلا أي واجهة فيها نقطة إخراج Bulk. */
    private static UsbInterface pickInterface(UsbDevice d) {
        UsbInterface fallback = null;
        for (int i = 0; i < d.getInterfaceCount(); i++) {
            UsbInterface f = d.getInterface(i);
            if (outEndpoint(f) == null) continue;
            if (f.getInterfaceClass() == UsbConstants.USB_CLASS_PRINTER) return f;
            if (fallback == null) fallback = f;
        }
        return fallback;
    }

    private static UsbEndpoint outEndpoint(UsbInterface f) {
        for (int i = 0; i < f.getEndpointCount(); i++) {
            UsbEndpoint e = f.getEndpoint(i);
            if (e.getType() == UsbConstants.USB_ENDPOINT_XFER_BULK && e.getDirection() == UsbConstants.USB_DIR_OUT) return e;
        }
        return null;
    }

    private static String keyOf(UsbDevice d) { return d.getVendorId() + ":" + d.getProductId(); }

    private static String nameOf(UsbDevice d) {
        String n = null;
        try { n = d.getProductName(); } catch (Exception e) { /* بلا صلاحية */ }
        if (n == null || n.trim().isEmpty()) n = "USB " + Integer.toHexString(d.getVendorId()) + ":" + Integer.toHexString(d.getProductId());
        return n;
    }

    /** الأجهزة المتصلة التي يمكنها الطباعة (فيها نقطة إخراج). */
    @PluginMethod
    public void list(PluginCall call) {
        try {
            JSArray arr = new JSArray();
            UsbManager m = mgr();
            if (m != null) for (UsbDevice d : m.getDeviceList().values()) {
                if (pickInterface(d) == null) continue;
                JSObject o = new JSObject();
                o.put("key", keyOf(d)); o.put("name", nameOf(d));
                arr.put(o);
            }
            // كل ما يراه الهاتف على منافذ USB (للتشخيص): يشمل ما ليس فيه نقطة إخراج
            JSArray all = new JSArray();
            if (m != null) for (UsbDevice d : m.getDeviceList().values()) {
                JSObject o = new JSObject();
                o.put("key", keyOf(d)); o.put("name", nameOf(d));
                JSArray fs = new JSArray();
                for (int i = 0; i < d.getInterfaceCount(); i++) {
                    UsbInterface f = d.getInterface(i);
                    JSObject x = new JSObject();
                    x.put("cls", f.getInterfaceClass()); x.put("out", outEndpoint(f) != null);
                    fs.put(x);
                }
                o.put("itf", fs); all.put(o);
            }
            JSObject r = new JSObject(); r.put("devices", arr); r.put("all", all); call.resolve(r);
        } catch (Exception e) { call.reject(String.valueOf(e.getMessage())); }
    }

    /** يرسل بايتات (base64) إلى الطابعة المحددة بمفتاحها؛ يطلب صلاحية USB من النظام عند الحاجة. */
    @PluginMethod
    public void print(final PluginCall call) {
        final String key = call.getString("key", "");
        final String b64 = call.getString("data", "");
        final UsbManager m = mgr();
        if (m == null) { call.reject("USB غير مدعوم على هذا الجهاز"); return; }
        UsbDevice found = null;
        for (UsbDevice d : m.getDeviceList().values()) if (keyOf(d).equals(key)) found = d;
        if (found == null) { call.reject("الطابعة غير متصلة بكابل USB"); return; }
        final UsbDevice dev = found;
        if (m.hasPermission(dev)) { send(m, dev, b64, call); return; }
        final Context ctx = getContext();
        final BroadcastReceiver rc = new BroadcastReceiver() {
            @Override public void onReceive(Context c, Intent i) {
                try { c.unregisterReceiver(this); } catch (Exception e) { /* تجاهل */ }
                if (m.hasPermission(dev)) send(m, dev, b64, call); else call.reject("لم يُمنح إذن USB للطابعة");
            }
        };
        IntentFilter f = new IntentFilter(ACT);
        if (Build.VERSION.SDK_INT >= 33) ctx.registerReceiver(rc, f, Context.RECEIVER_NOT_EXPORTED); else ctx.registerReceiver(rc, f);
        Intent in = new Intent(ACT); in.setPackage(ctx.getPackageName());
        int fl = PendingIntent.FLAG_UPDATE_CURRENT | (Build.VERSION.SDK_INT >= 31 ? PendingIntent.FLAG_MUTABLE : 0);
        m.requestPermission(dev, PendingIntent.getBroadcast(ctx, 0, in, fl));
    }

    private void send(final UsbManager m, final UsbDevice dev, final String b64, final PluginCall call) {
        new Thread(() -> {
            UsbDeviceConnection con = null; UsbInterface itf = null;
            try {
                itf = pickInterface(dev);
                if (itf == null) throw new Exception("لا توجد نقطة إخراج في الطابعة");
                UsbEndpoint ep = outEndpoint(itf);
                con = m.openDevice(dev);
                if (con == null) throw new Exception("تعذر فتح الاتصال بالطابعة");
                if (!con.claimInterface(itf, true)) throw new Exception("الطابعة مشغولة بتطبيق آخر");
                byte[] data = Base64.decode(b64, Base64.DEFAULT);
                for (int off = 0; off < data.length; off += CHUNK) {
                    int len = Math.min(CHUNK, data.length - off);
                    int n = con.bulkTransfer(ep, data, off, len, 8000);
                    if (n < 0) throw new Exception("انقطع الإرسال إلى الطابعة");
                }
                call.resolve();
            } catch (Exception e) {
                call.reject(String.valueOf(e.getMessage()));
            } finally {
                try { if (con != null) { if (itf != null) con.releaseInterface(itf); con.close(); } } catch (Exception e) { /* تجاهل */ }
            }
        }).start();
    }
}
