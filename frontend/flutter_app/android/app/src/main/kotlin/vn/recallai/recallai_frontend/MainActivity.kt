package vn.recallai.recallai_frontend

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var googleSignIn: GoogleSignInChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        googleSignIn = GoogleSignInChannel(this, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        googleSignIn?.dispose()
        googleSignIn = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
