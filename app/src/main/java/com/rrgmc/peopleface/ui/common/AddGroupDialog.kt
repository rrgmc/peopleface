package com.rrgmc.peopleface.ui.common

import android.util.Log
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.rrgmc.peopleface.R
import com.rrgmc.peopleface.appContainer
import com.rrgmc.peopleface.data.GroupFileReader
import com.rrgmc.peopleface.data.InvalidGroupFileException
import com.rrgmc.peopleface.data.NewerGroupFileException
import com.rrgmc.peopleface.data.SharedGroup
import com.rrgmc.peopleface.data.db.Role
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File

private const val PREVIEW_FACES = 5

private sealed interface Preview {
    class Ready(
        val group: SharedGroup,
        val icon: ByteArray?,
        val faces: List<Pair<ByteArray, Role>>,
        val nameExists: Boolean,
    ) : Preview

    class Failed(val message: Int) : Preview
}

/** Shows what is in the received group [file] and adds it as a new group if the user agrees. */
@Composable
fun AddGroupDialog(file: File, onAdded: (groupId: Long) -> Unit, onDismiss: () -> Unit) {
    val container = appContainer()
    val scope = rememberCoroutineScope()
    var busy by remember { mutableStateOf(false) }
    var addError by remember(file) { mutableStateOf<Preview?>(null) }
    val loaded by produceState<Preview?>(null, file) {
        value = null
        value = try {
            val names = container.repository.observeGroups().first().map { it.group.name }
            withContext(Dispatchers.IO) { loadPreview(file, names) }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            failure(e)
        }
    }
    val preview = addError ?: loaded
    val ready = preview as? Preview.Ready

    fun add() {
        busy = true
        scope.launch {
            try {
                onAdded(container.sharing.addGroup(file))
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                addError = failure(e)
            } finally {
                busy = false
            }
        }
    }

    AlertDialog(
        onDismissRequest = { if (!busy) onDismiss() },
        icon = ready?.let { { GroupIcon(it.icon, size = 56.dp) } },
        title = { Text(ready?.group?.name ?: stringResource(R.string.add_shared_group)) },
        text = {
            when (preview) {
                null -> LinearProgressIndicator(Modifier.fillMaxWidth())
                is Preview.Failed -> Text(stringResource(preview.message))
                is Preview.Ready -> PreviewContent(preview, busy)
            }
        },
        confirmButton = {
            if (preview !is Preview.Failed) {
                TextButton(enabled = ready != null && !busy, onClick = ::add) {
                    Text(stringResource(R.string.add_shared_group_confirm))
                }
            }
        },
        dismissButton = {
            TextButton(enabled = !busy, onClick = onDismiss) {
                Text(stringResource(if (preview is Preview.Failed) R.string.close else R.string.cancel))
            }
        },
    )
}

@Composable
private fun PreviewContent(preview: Preview.Ready, busy: Boolean) {
    val families = preview.group.families.size
    val people = preview.group.people.size
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text(
            pluralStringResource(R.plurals.families_count, families, families) +
                " · " + pluralStringResource(R.plurals.people_count, people, people),
            modifier = Modifier.align(Alignment.CenterHorizontally),
        )
        if (preview.faces.isNotEmpty()) {
            Row(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier.align(Alignment.CenterHorizontally),
            ) {
                preview.faces.forEach { (thumb, role) -> Avatar(thumb, role, size = 40.dp) }
            }
        }
        Text(stringResource(R.string.add_shared_group_text))
        if (preview.nameExists) {
            Text(stringResource(R.string.add_shared_group_exists), color = MaterialTheme.colorScheme.error)
        }
        if (busy) LinearProgressIndicator(Modifier.fillMaxWidth())
    }
}

private fun loadPreview(file: File, existingNames: List<String>): Preview = GroupFileReader(file).use { reader ->
    Preview.Ready(
        group = reader.group,
        icon = reader.icon(),
        faces = reader.group.people.asSequence()
            .mapNotNull { person -> person.thumbnail?.let { reader.thumb(it) to person.role } }
            .take(PREVIEW_FACES).toList(),
        nameExists = existingNames.any { it.equals(reader.group.name, ignoreCase = true) },
    )
}

private fun failure(e: Exception): Preview {
    Log.e("PeopleFace", "Cannot add the shared group", e)
    return Preview.Failed(
        when (e) {
            is NewerGroupFileException -> R.string.shared_group_newer
            is InvalidGroupFileException -> R.string.shared_group_invalid
            else -> R.string.shared_group_failed
        }
    )
}
