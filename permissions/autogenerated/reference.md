## Default Permission

This permission set configures which
sharehub features are exposed by default.

#### Granted Permissions

It allows access to all share commands: sharing content out
(`share_text`, `share_file`) and consuming inbound shares
(`get_pending_shares`, `read_shared_item`, `clear_pending_shares`).

#### This default permission set includes the following:

- `allow-share-text`
- `allow-share-file`
- `allow-get-pending-shares`
- `allow-read-shared-item`
- `allow-clear-pending-shares`

## Permission Table

<table>
<tr>
<th>Identifier</th>
<th>Description</th>
</tr>


<tr>
<td>

`sharehub:allow-clear-pending-shares`

</td>
<td>

Enables the clear_pending_shares command without any pre-configured scope.

</td>
</tr>

<tr>
<td>

`sharehub:deny-clear-pending-shares`

</td>
<td>

Denies the clear_pending_shares command without any pre-configured scope.

</td>
</tr>

<tr>
<td>

`sharehub:allow-get-pending-shares`

</td>
<td>

Enables the get_pending_shares command without any pre-configured scope.

</td>
</tr>

<tr>
<td>

`sharehub:deny-get-pending-shares`

</td>
<td>

Denies the get_pending_shares command without any pre-configured scope.

</td>
</tr>

<tr>
<td>

`sharehub:allow-read-shared-item`

</td>
<td>

Enables the read_shared_item command without any pre-configured scope.

</td>
</tr>

<tr>
<td>

`sharehub:deny-read-shared-item`

</td>
<td>

Denies the read_shared_item command without any pre-configured scope.

</td>
</tr>

<tr>
<td>

`sharehub:allow-share-file`

</td>
<td>

Enables the share_file command without any pre-configured scope.

</td>
</tr>

<tr>
<td>

`sharehub:deny-share-file`

</td>
<td>

Denies the share_file command without any pre-configured scope.

</td>
</tr>

<tr>
<td>

`sharehub:allow-share-text`

</td>
<td>

Enables the share_text command without any pre-configured scope.

</td>
</tr>

<tr>
<td>

`sharehub:deny-share-text`

</td>
<td>

Denies the share_text command without any pre-configured scope.

</td>
</tr>
</table>
