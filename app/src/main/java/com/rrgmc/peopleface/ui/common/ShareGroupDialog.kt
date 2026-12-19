package com.rrgmc.peopleface.ui.common

import android.content.ClipData
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.util.Log
import android.widget.Toast
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Checkbox
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import com.rrgmc.peopleface.MainActivity
import com.rrgmc.peopleface.R
import com.rrgmc.peopleface.appContainer
import com.rrgmc.peopleface.data.GroupSharing
import com.rrgmc.peopleface.share.writeFaceSheet
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import java.io.File

/** Asks how to share the group, then opens Android's share menu with the file. */
@Composable
fun ShareGroupDialog(groupId: Long, groupName: String, peopleCount: Int, onDismiss: () -> Unit) {
    val context = LocalContext.current
    val container = appContainer()
    val scope = rememberCoroutineScope()
    var asPdf by rememberSaveable { mutableStateOf(false) }
    var includeNotes by rememberSaveable { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    val individuals = stringResource(R.string.individuals)
    val failed = stringResource(R.string.share_group_failed)

    fun share() {
        busy = true
        scope.launch {
            try {
                val sharing = container.sharing
                if (asPdf) {
                    val file = sharing.newShareFile(groupName, "pdf")
                    file.outputStream().use { writeFaceSheet(container.repository, groupId, individuals, it) }
                    openShareMenu(context, file, "application/pdf")
                } else {
                    val file = sharing.newShareFile(groupName, GroupSharing.GROUP_EXTENSION)
                    file.outputStream().use { sharing.writeGroup(groupId, includeNotes, it) }
                    openShareMenu(context, file, GroupSharing.GROUP_MIME_TYPE)
                }
                onDismiss()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.e("PeopleFace", "Cannot share group", e)
                Toast.makeText(context, failed, Toast.LENGTH_LONG).show()
            } finally {
                busy = false
            }
        }
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.share_group)) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState())) {
                Text(pluralStringResource(R.plurals.share_group_warning, peopleCount, peopleCount))
                Column(Modifier.selectableGroup().padding(top = 12.dp)) {
                    FormatOption(
                        stringResource(R.string.share_as_group), stringResource(R.string.share_as_group_hint),
                        selected = !asPdf, enabled = !busy, onSelect = { asPdf = false },
                    )
                    FormatOption(
                        stringResource(R.string.share_as_pdf), stringResource(R.string.share_as_pdf_hint),
                        selected = asPdf, enabled = !busy, onSelect = { asPdf = true },
                    )
                }
                if (!asPdf) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        modifier = Modifier.fillMaxWidth().padding(top = 8.dp).toggleable(
                            value = includeNotes, enabled = !busy, role = Role.Checkbox,
                            onValueChange = { includeNotes = it },
                        ),
                    ) {
                        Checkbox(includeNotes, onCheckedChange = null, Modifier.padding(12.dp))
                        Text(stringResource(R.string.share_include_notes))
                    }
                }
                if (busy) LinearProgressIndicator(Modifier.fillMaxWidth().padding(top = 12.dp))
            }
        },
        confirmButton = { TextButton(enabled = !busy, onClick = ::share) { Text(stringResource(R.string.share)) } },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(R.string.cancel)) } },
    )
}

@Composable
private fun FormatOption(title: String, hint: String, selected: Boolean, enabled: Boolean, onSelect: () -> Unit) {
    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier.fillMaxWidth()
            .selectable(selected, enabled = enabled, role = Role.RadioButton, onClick = onSelect),
    ) {
        RadioButton(selected, onClick = null, Modifier.padding(12.dp))
        Column(Modifier.padding(vertical = 8.dp)) {
            Text(title, style = MaterialTheme.typography.bodyLarge)
            Text(hint, style = MaterialTheme.typography.bodySmall)
        }
    }
}

private fun openShareMenu(context: Context, file: File, mimeType: String) {
    val uri = FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", file)
    val send = Intent(Intent.ACTION_SEND)
        .setType(mimeType)
        .putExtra(Intent.EXTRA_STREAM, uri)
        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    send.clipData = ClipData.newRawUri(file.name, uri) // lets the share menu itself read the file's name
    // This app takes group files too, but sending one to itself would only make a copy.
    val self = arrayOf(ComponentName(context, MainActivity::class.java))
    context.startActivity(Intent.createChooser(send, null).putExtra(Intent.EXTRA_EXCLUDE_COMPONENTS, self))
}
