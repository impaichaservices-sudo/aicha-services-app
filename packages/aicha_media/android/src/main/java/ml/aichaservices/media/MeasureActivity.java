package ml.aichaservices.media;

import android.Manifest;
import android.app.Activity;
import android.content.Context;
import android.content.pm.PackageManager;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.RectF;
import android.graphics.Typeface;
import android.opengl.GLES11Ext;
import android.opengl.GLES20;
import android.opengl.GLSurfaceView;
import android.opengl.Matrix;
import android.os.Build;
import android.os.Bundle;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.Surface;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowManager;
import android.widget.Button;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;

import com.google.ar.core.Anchor;
import com.google.ar.core.ArCoreApk;
import com.google.ar.core.Camera;
import com.google.ar.core.Config;
import com.google.ar.core.Coordinates2d;
import com.google.ar.core.Frame;
import com.google.ar.core.HitResult;
import com.google.ar.core.Plane;
import com.google.ar.core.Point;
import com.google.ar.core.Pose;
import com.google.ar.core.Session;
import com.google.ar.core.Trackable;
import com.google.ar.core.TrackingState;

import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.FloatBuffer;
import java.util.ArrayList;
import java.util.List;

import javax.microedition.khronos.egl.EGLConfig;
import javax.microedition.khronos.opengles.GL10;

/**
 * Mesure d'un point à un autre avec la caméra (ARCore), comme « Mesures » sur iPhone.
 * On vise avec le viseur, on ajoute le point A puis le point B : la distance s'affiche.
 * Le résultat (liste des distances en cm) est renvoyé à Flutter par [MeasureBridge].
 */
public class MeasureActivity extends Activity implements GLSurfaceView.Renderer {

    private GLSurfaceView glView;
    private Overlay overlay;
    private TextView hint;
    private Button addBtn;
    private Session session;
    private boolean installRequested = false;
    private int viewW = 1, viewH = 1;
    private boolean geometryChanged = true;

    // Viseur
    private volatile Pose aim = null;
    private volatile boolean tracking = false;
    // Demandes des boutons, traitées dans la boucle de dessin (fil ARCore)
    private volatile boolean addRequested = false;
    private volatile int undoRequested = 0;
    // Points posés (par paires : A-B, A-B…)
    private final List<Anchor> anchors = new ArrayList<>();
    private final float[] view = new float[16];
    private final float[] proj = new float[16];
    private final float[] vp = new float[16];

    // Fond caméra
    private int camTex = -1;
    private int prog;
    private FloatBuffer quad, quadTex;
    private static final float[] QUAD = {-1f, -1f, +1f, -1f, -1f, +1f, +1f, +1f};

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        FrameLayout root = new FrameLayout(this);

        glView = new GLSurfaceView(this);
        glView.setPreserveEGLContextOnPause(true);
        glView.setEGLContextClientVersion(2);
        glView.setEGLConfigChooser(8, 8, 8, 8, 16, 0);
        glView.setRenderer(this);
        glView.setRenderMode(GLSurfaceView.RENDERMODE_CONTINUOUSLY);
        root.addView(glView, new FrameLayout.LayoutParams(-1, -1));

        overlay = new Overlay(this);
        root.addView(overlay, new FrameLayout.LayoutParams(-1, -1));

        hint = new TextView(this);
        hint.setTextColor(Color.WHITE);
        hint.setTextSize(TypedValue.COMPLEX_UNIT_SP, 17);
        hint.setTypeface(Typeface.DEFAULT_BOLD);
        hint.setGravity(Gravity.CENTER);
        hint.setBackgroundColor(0x99000000);
        int p = dp(12);
        hint.setPadding(p, dp(36), p, p);
        hint.setText("Bougez doucement le téléphone pour repérer le mur ou le sol…");
        root.addView(hint, new FrameLayout.LayoutParams(-1, -2, Gravity.TOP));

        LinearLayout bar = new LinearLayout(this);
        bar.setOrientation(LinearLayout.HORIZONTAL);
        bar.setGravity(Gravity.CENTER);
        bar.setBackgroundColor(0x99000000);
        bar.setPadding(p, p, p, dp(24));
        Button undo = button("Annuler", 0xFF616161);
        addBtn = button("+ Point", 0xFF1E8B09);
        Button done = button("Terminer", 0xFF36BE19);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0, dp(56), 1f);
        lp.setMargins(dp(4), 0, dp(4), 0);
        LinearLayout.LayoutParams big = new LinearLayout.LayoutParams(0, dp(56), 1.4f);
        big.setMargins(dp(4), 0, dp(4), 0);
        bar.addView(undo, lp);
        bar.addView(addBtn, big);
        bar.addView(done, lp);
        root.addView(bar, new FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM));

        undo.setOnClickListener(v -> undoRequested++);
        addBtn.setOnClickListener(v -> addPoint());
        done.setOnClickListener(v -> finishWithResult());

        setContentView(root);
    }

    private Button button(String text, int color) {
        Button b = new Button(this);
        b.setText(text);
        b.setAllCaps(false);
        b.setTextColor(Color.WHITE);
        b.setTextSize(TypedValue.COMPLEX_UNIT_SP, 16);
        b.setTypeface(Typeface.DEFAULT_BOLD);
        b.setBackgroundColor(color);
        return b;
    }

    private int dp(int v) {
        return (int) (v * getResources().getDisplayMetrics().density + 0.5f);
    }

    @Override
    protected void onResume() {
        super.onResume();
        if (Build.VERSION.SDK_INT < 24) {
            fail("Ce téléphone est trop ancien pour la mesure avec la caméra.");
            return;
        }
        if (checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(new String[]{Manifest.permission.CAMERA}, 7401);
            return;
        }
        if (session == null) {
            try {
                ArCoreApk.InstallStatus st =
                        ArCoreApk.getInstance().requestInstall(this, !installRequested);
                if (st == ArCoreApk.InstallStatus.INSTALL_REQUESTED) {
                    installRequested = true;
                    return;
                }
                session = new Session(this);
                Config c = new Config(session);
                c.setPlaneFindingMode(Config.PlaneFindingMode.HORIZONTAL_AND_VERTICAL);
                c.setFocusMode(Config.FocusMode.AUTO);
                c.setUpdateMode(Config.UpdateMode.LATEST_CAMERA_IMAGE);
                if (session.isDepthModeSupported(Config.DepthMode.AUTOMATIC)) {
                    c.setDepthMode(Config.DepthMode.AUTOMATIC);
                }
                session.configure(c);
            } catch (Throwable e) {
                fail("La mesure avec la caméra n'est pas possible sur ce téléphone.");
                return;
            }
        }
        try {
            session.resume();
        } catch (Throwable e) {
            fail("La caméra n'a pas pu démarrer. Fermez les autres applications et réessayez.");
            return;
        }
        glView.onResume();
    }

    @Override
    protected void onPause() {
        super.onPause();
        if (session != null) {
            glView.onPause();
            session.pause();
        }
    }

    @Override
    protected void onDestroy() {
        super.onDestroy();
        if (session != null) {
            session.close();
            session = null;
        }
        MeasureBridge.deliver(null); // fermé sans « Terminer »
    }

    @Override
    public void onRequestPermissionsResult(int code, String[] perms, int[] res) {
        super.onRequestPermissionsResult(code, perms, res);
        if (code == 7401 && (res.length == 0 || res[0] != PackageManager.PERMISSION_GRANTED)) {
            fail("La caméra n'est pas autorisée.");
        }
    }

    private void fail(String msg) {
        MeasureBridge.deliverError(msg);
        finish();
    }

    private void addPoint() {
        if (session == null || aim == null) {
            hint.setText("Visez une surface : le rond doit devenir vert.");
            return;
        }
        addRequested = true;
    }

    private List<Double> distances() {
        List<Double> out = new ArrayList<>();
        synchronized (anchors) {
            for (int i = 0; i + 1 < anchors.size(); i += 2) {
                out.add(dist(anchors.get(i).getPose(), anchors.get(i + 1).getPose()) * 100.0);
            }
        }
        return out;
    }

    private void finishWithResult() {
        MeasureBridge.deliver(distances());
        finish();
    }

    static double dist(Pose a, Pose b) {
        float dx = a.tx() - b.tx(), dy = a.ty() - b.ty(), dz = a.tz() - b.tz();
        return Math.sqrt(dx * dx + dy * dy + dz * dz);
    }

    static String label(double m) {
        double cm = m * 100.0;
        if (cm < 100) return String.format(java.util.Locale.FRANCE, "%.1f cm", cm);
        return String.format(java.util.Locale.FRANCE, "%.2f m", m);
    }

    // ---------- OpenGL ----------

    @Override
    public void onSurfaceCreated(GL10 gl, EGLConfig config) {
        GLES20.glClearColor(0f, 0f, 0f, 1f);
        int[] t = new int[1];
        GLES20.glGenTextures(1, t, 0);
        camTex = t[0];
        GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, camTex);
        GLES20.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE);
        GLES20.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE);
        GLES20.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR);
        GLES20.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR);

        quad = ByteBuffer.allocateDirect(QUAD.length * 4).order(ByteOrder.nativeOrder()).asFloatBuffer();
        quad.put(QUAD).position(0);
        quadTex = ByteBuffer.allocateDirect(QUAD.length * 4).order(ByteOrder.nativeOrder()).asFloatBuffer();

        String vs = "attribute vec4 a_Pos; attribute vec2 a_Tex; varying vec2 v_Tex;"
                + "void main(){ gl_Position = a_Pos; v_Tex = a_Tex; }";
        String fs = "#extension GL_OES_EGL_image_external : require\n"
                + "precision mediump float; varying vec2 v_Tex; uniform samplerExternalOES u_Tex;"
                + "void main(){ gl_FragColor = texture2D(u_Tex, v_Tex); }";
        prog = GLES20.glCreateProgram();
        GLES20.glAttachShader(prog, shader(GLES20.GL_VERTEX_SHADER, vs));
        GLES20.glAttachShader(prog, shader(GLES20.GL_FRAGMENT_SHADER, fs));
        GLES20.glLinkProgram(prog);
        geometryChanged = true;
    }

    private static int shader(int type, String src) {
        int s = GLES20.glCreateShader(type);
        GLES20.glShaderSource(s, src);
        GLES20.glCompileShader(s);
        return s;
    }

    @Override
    public void onSurfaceChanged(GL10 gl, int w, int h) {
        GLES20.glViewport(0, 0, w, h);
        viewW = Math.max(1, w);
        viewH = Math.max(1, h);
        geometryChanged = true;
    }

    private int rotation() {
        try {
            return getWindowManager().getDefaultDisplay().getRotation();
        } catch (Throwable e) {
            return Surface.ROTATION_0;
        }
    }

    @Override
    public void onDrawFrame(GL10 gl) {
        GLES20.glClear(GLES20.GL_COLOR_BUFFER_BIT | GLES20.GL_DEPTH_BUFFER_BIT);
        Session s = session;
        if (s == null) return;
        try {
            if (geometryChanged) {
                s.setDisplayGeometry(rotation(), viewW, viewH);
                geometryChanged = false;
            }
            s.setCameraTextureName(camTex);
            Frame frame = s.update();
            if (frame.hasDisplayGeometryChanged() || quadTex.get(0) == 0f && quadTex.get(1) == 0f) {
                quad.position(0);
                quadTex.position(0);
                frame.transformCoordinates2d(Coordinates2d.OPENGL_NORMALIZED_DEVICE_COORDINATES, quad,
                        Coordinates2d.TEXTURE_NORMALIZED, quadTex);
                quad.position(0);
                quadTex.position(0);
            }
            if (frame.getTimestamp() != 0) drawBackground();

            Camera cam = frame.getCamera();
            tracking = cam.getTrackingState() == TrackingState.TRACKING;
            if (!tracking) {
                aim = null;
                overlay.update(null, null, null);
                return;
            }
            cam.getViewMatrix(view, 0);
            cam.getProjectionMatrix(proj, 0, 0.05f, 50f);
            Matrix.multiplyMM(vp, 0, proj, 0, view, 0);

            // Visée au centre de l'écran
            Pose hit = null;
            for (HitResult r : frame.hitTest(viewW / 2f, viewH / 2f)) {
                Trackable t = r.getTrackable();
                if (t instanceof Plane && ((Plane) t).isPoseInPolygon(r.getHitPose())) {
                    hit = r.getHitPose();
                    break;
                }
                if (t instanceof Point
                        && ((Point) t).getOrientationMode() == Point.OrientationMode.ESTIMATED_SURFACE_NORMAL) {
                    hit = r.getHitPose();
                    break;
                }
                if (t.getClass().getSimpleName().equals("DepthPoint")) {
                    hit = r.getHitPose();
                    break;
                }
            }
            aim = hit;
            while (undoRequested > 0) {
                undoRequested--;
                synchronized (anchors) {
                    if (!anchors.isEmpty()) anchors.remove(anchors.size() - 1).detach();
                }
            }
            if (addRequested) {
                addRequested = false;
                if (hit != null) {
                    Anchor a = s.createAnchor(hit);
                    synchronized (anchors) {
                        anchors.add(a);
                    }
                }
            }

            List<float[]> pts = new ArrayList<>();
            List<Pose> poses = new ArrayList<>();
            synchronized (anchors) {
                for (Anchor a : anchors) {
                    if (a.getTrackingState() == TrackingState.STOPPED) continue;
                    Pose p = a.getPose();
                    poses.add(p);
                    pts.add(project(p));
                }
            }
            float[] aimPt = hit == null ? null : project(hit);
            // Ligne en direct entre le dernier point et le viseur
            String live = null;
            if (hit != null && poses.size() % 2 == 1) {
                live = label(dist(poses.get(poses.size() - 1), hit));
            }
            List<String> labels = new ArrayList<>();
            for (int i = 0; i + 1 < poses.size(); i += 2) {
                labels.add(label(dist(poses.get(i), poses.get(i + 1))));
            }
            overlay.update(pts, labels, new Object[]{aimPt, live});
        } catch (Throwable ignored) {
        }
    }

    private float[] project(Pose p) {
        float[] w = {p.tx(), p.ty(), p.tz(), 1f};
        float[] c = new float[4];
        Matrix.multiplyMV(c, 0, vp, 0, w, 0);
        if (c[3] <= 0.0001f) return null;
        float x = (c[0] / c[3] + 1f) / 2f * viewW;
        float y = (1f - c[1] / c[3]) / 2f * viewH;
        return new float[]{x, y};
    }

    private void drawBackground() {
        GLES20.glDisable(GLES20.GL_DEPTH_TEST);
        GLES20.glDepthMask(false);
        GLES20.glActiveTexture(GLES20.GL_TEXTURE0);
        GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, camTex);
        GLES20.glUseProgram(prog);
        int aPos = GLES20.glGetAttribLocation(prog, "a_Pos");
        int aTex = GLES20.glGetAttribLocation(prog, "a_Tex");
        GLES20.glUniform1i(GLES20.glGetUniformLocation(prog, "u_Tex"), 0);
        quad.position(0);
        quadTex.position(0);
        GLES20.glVertexAttribPointer(aPos, 2, GLES20.GL_FLOAT, false, 0, quad);
        GLES20.glVertexAttribPointer(aTex, 2, GLES20.GL_FLOAT, false, 0, quadTex);
        GLES20.glEnableVertexAttribArray(aPos);
        GLES20.glEnableVertexAttribArray(aTex);
        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4);
        GLES20.glDisableVertexAttribArray(aPos);
        GLES20.glDisableVertexAttribArray(aTex);
        GLES20.glDepthMask(true);
        GLES20.glEnable(GLES20.GL_DEPTH_TEST);
    }

    // ---------- Dessin des points, lignes et distances ----------

    private class Overlay extends View {
        private List<float[]> pts;
        private List<String> labels;
        private float[] aimPt;
        private String live;
        private boolean hasAim;
        private final Paint line = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Paint dot = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Paint text = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Paint pill = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Paint ring = new Paint(Paint.ANTI_ALIAS_FLAG);

        Overlay(Context c) {
            super(c);
            line.setColor(Color.WHITE);
            line.setStrokeWidth(dp(3));
            dot.setColor(Color.WHITE);
            text.setColor(0xFF1E8B09);
            text.setTextSize(dp(17));
            text.setTypeface(Typeface.DEFAULT_BOLD);
            text.setTextAlign(Paint.Align.CENTER);
            pill.setColor(Color.WHITE);
            ring.setStyle(Paint.Style.STROKE);
            ring.setStrokeWidth(dp(3));
        }

        void update(List<float[]> p, List<String> l, Object[] aimAndLive) {
            pts = p;
            labels = l;
            aimPt = aimAndLive == null ? null : (float[]) aimAndLive[0];
            live = aimAndLive == null ? null : (String) aimAndLive[1];
            hasAim = aimPt != null;
            post(() -> {
                invalidate();
                int n = p == null ? 0 : p.size();
                if (!tracking) {
                    hint.setText("Bougez doucement le téléphone pour repérer le mur ou le sol…");
                } else if (!hasAim) {
                    hint.setText("Visez une surface avec le rond (il devient vert).");
                } else if (n % 2 == 0) {
                    hint.setText(n == 0
                            ? "Visez le début, puis appuyez sur « + Point »."
                            : "Mesure " + (n / 2) + " faite. Ajoutez une autre mesure ou appuyez sur « Terminer ».");
                } else {
                    hint.setText("Visez la fin, puis appuyez sur « + Point ».");
                }
                addBtn.setAlpha(hasAim ? 1f : 0.5f);
            });
        }

        @Override
        protected void onDraw(Canvas c) {
            super.onDraw(c);
            float cx = getWidth() / 2f, cy = getHeight() / 2f;
            List<float[]> p = pts;
            if (p != null) {
                for (int i = 0; i + 1 < p.size(); i += 2) {
                    float[] a = p.get(i), b = p.get(i + 1);
                    if (a == null || b == null) continue;
                    c.drawLine(a[0], a[1], b[0], b[1], line);
                    if (labels != null && i / 2 < labels.size()) {
                        drawLabel(c, (a[0] + b[0]) / 2f, (a[1] + b[1]) / 2f, labels.get(i / 2));
                    }
                }
                for (float[] a : p) if (a != null) c.drawCircle(a[0], a[1], dp(7), dot);
                // ligne en direct
                if (p.size() % 2 == 1 && p.get(p.size() - 1) != null && hasAim) {
                    float[] a = p.get(p.size() - 1);
                    c.drawLine(a[0], a[1], cx, cy, line);
                    if (live != null) drawLabel(c, (a[0] + cx) / 2f, (a[1] + cy) / 2f, live);
                }
            }
            ring.setColor(hasAim ? 0xFF36BE19 : 0xFFFF5252);
            c.drawCircle(cx, cy, dp(18), ring);
            c.drawCircle(cx, cy, dp(3), dot);
        }

        private void drawLabel(Canvas c, float x, float y, String s) {
            float w = text.measureText(s) / 2f + dp(10);
            RectF r = new RectF(x - w, y - dp(20), x + w, y + dp(10));
            c.drawRoundRect(r, dp(14), dp(14), pill);
            c.drawText(s, x, y + dp(2), text);
        }
    }

    /** Lien avec le plugin Flutter (un seul écran de mesure à la fois). */
    public static class MeasureBridge {
        interface Callback {
            void done(List<Double> cm, String error);
        }

        private static Callback pending;

        static void start(Activity from, Callback cb) {
            if (pending != null) pending.done(null, null);
            pending = cb;
            from.startActivity(new android.content.Intent(from, MeasureActivity.class));
        }

        static void deliver(List<Double> cm) {
            Callback c = pending;
            pending = null;
            if (c != null) c.done(cm, null);
        }

        static void deliverError(String e) {
            Callback c = pending;
            pending = null;
            if (c != null) c.done(null, e);
        }
    }
}
