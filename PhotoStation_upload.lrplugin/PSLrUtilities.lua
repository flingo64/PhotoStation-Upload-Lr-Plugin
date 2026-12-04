--[[----------------------------------------------------------------------------

PSLrUtilities.lua
This file is part of Photo StatLr - Lightroom plugin.
Copyright(c) 2015-2026, Martin Messmer

Lightroom utilities:
	- printError

	- isVideo
	- isRAW

	- iso8601ToTime
	- getDateTimeOriginal

	- getPublishPath
	- getCollectionPath
	- getCollectionUploadPath

	- isDynamicAlbumPath
	- evaluatePlaceholderString

	- getPublishServiceByName

	- getKeywordPhotos
	- addKeywordSynonyms
	- removeKeywordSynonyms
	- replaceKeywordSynonyms
	- renameKeyword
	- deleteKeyword

	- getPhotoKeywordObjects
	- addPhotoKeyword
	- removePhotoKeyword
	- createAndAddPhotoKeywordHierarchy

	- getPhotoPluginMetaCommentInfo
	- setPhotoPluginMetaCommentInfo

	- getPublishedPhotoByRemoteId

	- convertCollection
	- convertAllPhotos

	- getDefaultCollectionSettings

Photo StatLr is free software: you can redistribute it and/or modify
it under the terms of the GNU General Public License as published by
the Free Software Foundation, either version 3 of the License, or
(at your option) any later version.

Photo StatLr is distributed in the hope that it will be useful,
but WITHOUT ANY WARRANTY; without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
GNU General Public License for more details.

You should have received a copy of the GNU General Public License
along with Photo StatLr.  If not, see <http://www.gnu.org/licenses/>.

]]
--------------------------------------------------------------------------------

-- Lightroom API
local LrApplication 	= import 'LrApplication'
local LrDate 			= import 'LrDate'
local LrDialogs 		= import 'LrDialogs'
local LrFileUtils 		= import 'LrFileUtils'
local LrPathUtils 		= import 'LrPathUtils'
local LrPrefs			= import 'LrPrefs'
local LrProgressScope 	= import 'LrProgressScope'

--====== local functions =====================================================--

--====== global functions ====================================================--

PSLrUtilities = {}

---------------------- Path routines suitable for Photo Servers ---------------------------------------
-- These routines are equivalents to LrPathUtils functions, but won't change umlaut encoding

function PSLrUtilities.addExtension(basename, extension)
	writeLogfile(5, string.format("PSLrUtilities.addExtension(%s, %s) returns %s\n", basename, extension, basename .. '.' .. extension))
	return basename .. '.' .. extension
end

function PSLrUtilities.child(parent, leaf)
	local child = iif(parent == '/', '', parent) .. '/' .. leaf
	writeLogfile(5, string.format("PSLrUtilities.child(%s, %s) returns %s\n", parent, leaf, child))
	return child
end

function PSLrUtilities.extension(path)
	local extension = string.match(path, '.*%.([^%.]+)')
	if extension == nil then extension = '' end
	writeLogfile(5, string.format("PSLrUtilities.extension(%s) returns '%s'\n", path, extension))
	return extension
end

function PSLrUtilities.leafName(path)
    local leafName = string.match(path, '.*[/\\]([^/\\]+)') or string.match(path, '([^/\\]+)')
	writeLogfile(5, string.format("PSLrUtilities.leafName(%s) returns %s\n", path, leafName))
	return leafName
end

function PSLrUtilities.makeRelative(path, base)
	-- we cannot use string.gsub to remove the base from the path, because it may contain regexp metachars
	local startIdx, stopIdx = string.find (path, base, 1, true)
	local result

	if startIdx == 1 then
		result = string.gsub(string.sub(path, stopIdx + 1, 1000), '^[/\\]', '')
	else
  		result = path
	end
	writeLogfile(5, string.format("PSLrUtilities.makeRelative(%s, %s) returns %s\n", path, base, result))
	return result
end

function PSLrUtilities.parent(path)
	local parent = string.match(path, '(.+)[/\\][^/\\]+')
	if parent == nil then parent = '/' end
	writeLogfile(5, string.format("PSLrUtilities.parent(%s) returns %s\n", path, parent))

	return parent
end

function PSLrUtilities.removeExtension(path)
	local basename = string.match(path, '(.+)%.[^.]+')
	if basename == nil then basename = path end
	writeLogfile(5, string.format("PSLrUtilities.removeExtension(%s) returns %s\n", path, basename))
	return basename
end

function PSLrUtilities.replaceExtension(path, extension)
	writeLogfile(5, string.format("PSLrUtilities.addExtension(%s, %s) returns %s\n", path, extension, PSLrUtilities.addExtension(PSLrUtilities.removeExtension(path), extension)))
	return PSLrUtilities.addExtension(PSLrUtilities.removeExtension(path), extension)
end

--------------------------------------------------------------------------------------------
-- printError()
-- Cleanup handler for a function context
function PSLrUtilities.printError(success, message)
    if not success then
		writeLogfile(1, 	string.format("That does it, I'm leaving! Internal error: '%s'\n", ifnil(message, 'Unknown error')))
    end
end


---------------------- isRAW() ----------------------------------------------------------
-- isRAW(filename)
-- returns true if filename extension is one of the Lr supported RAW photo formats
function PSLrUtilities.isRAW(filename)
	return iif(string.find('3fr,arw,cr2,dng,dcr,erf,mef,mrw,nef,orf,pef,raf,raw,rw2,srw,x3f',
							string.lower(LrPathUtils.extension(filename)), 1, true),
				true, false)
end

---------------------- isVideo() ----------------------------------------------------------
-- isVideo(filename)
-- returns true if filename extension is one of the Lr supported video extensions
function PSLrUtilities.isVideo(filename)
	return iif(string.find('3gp,3gpp,avchd,avi,m2t,m2ts,m4v,mov,mp4,mpe,mpg,mts',
							string.lower(LrPathUtils.extension(filename)), 1, true),
				true, false)
end

---------------------- iso8601ToTime(timeISO8601) ----------------------------------------------------------
-- iso8601ToTime(dateTimeISO8601)
-- returns Cocoa timestamp as used all through out Lr
function PSLrUtilities.iso8601ToTime(dateTimeISO8601)
	-- ISO8601: YYYY-MM-DD{THH:mm:{ss{Zssss}}
	-- date is mandatory, time as whole, seconds and timezone may or may not be present, e.g.:
        --	srcDateTimeISO8601 = '2016-07-06T17:16:15Z-3600'
        --	srcDateTimeISO8601 = '2016-07-06T17:16:15Z'
        --	srcDateTimeISO8601 = '2016-07-06T17:16:15'
        --	srcDateTimeISO8601 = '2016-07-06T17:16'
        --	srcDateTimeISO8601 = '2016-07-06'

	local year, month, day, hour, minute, second, tzone = string.match(dateTimeISO8601, '(%d%d%d%d)%-(%d%d)%-(%d%d)T*(%d*):*(%d*):*(%d*)Z*([%-%+]*%d*)')
	return LrDate.timeFromComponents(tonumber(ifnil(year, "2001")), tonumber(ifnil(month,"1")), tonumber(ifnil(day, "1")),
									 tonumber(ifnil(hour, "0")), tonumber(ifnil(minute, "0")), tonumber(ifnil(second, "0")),
									 iif(ifnil(tzone, '') == '', "local", tzone))
end

------------- getDateTimeOriginal -------------------------------------------------------------------
-- getDateTimeOriginal(srcPhoto)
-- get the DateTimeOriginal (capture date) of a photo or whatever comes close to it
-- tries various methods to get the info including Lr metadata, file infos
-- returns a unix timestamp and a boolean indicating if we found a real DateTimeOrig
function PSLrUtilities.getDateTimeOriginal(srcPhoto)
	local srcDateTime = nil
	local srcDateTimeISO8601 = nil
	local isOrigDateTime = false

 	if srcPhoto:getRawMetadata("dateTimeOriginal") then
		writeLogfile(3, "getDateTimeOriginal():	dateTimeOriginal found \n")
		srcDateTime = srcPhoto:getRawMetadata("dateTimeOriginal")
		isOrigDateTime = true
		writeLogfile(3, "	dateTimeOriginal: " .. LrDate.timeToUserFormat(srcDateTime, "%Y-%m-%d %H:%M:%S", false ) .. "\n")
	elseif srcPhoto:getRawMetadata("dateTimeOriginalISO8601") then
		writeLogfile(3, "getDateTimeOriginal():	dateTimeOriginalISO8601 found \n")
		srcDateTimeISO8601 	= srcPhoto:getRawMetadata("dateTimeOriginalISO8601")
		srcDateTime 		= PSLrUtilities.iso8601ToTime(srcDateTimeISO8601)
		isOrigDateTime = true
		writeLogfile(3, string.format("	dateTimeOriginalISO8601: %s (%s)\n", srcDateTimeISO8601, LrDate.timeToUserFormat(srcDateTime, "%Y-%m-%d %H:%M:%S", false)))
	elseif srcPhoto:getRawMetadata("dateTimeDigitized") then
		writeLogfile(3, "getDateTimeOriginal():	dateTimeDigitized found \n")
		srcDateTime = srcPhoto:getRawMetadata("dateTimeDigitized")
		writeLogfile(3, "	dateTimeDigitized: " .. LrDate.timeToUserFormat(srcDateTime, "%Y-%m-%d %H:%M:%S", false ) .. "\n")
	elseif srcPhoto:getRawMetadata("dateTimeDigitizedISO8601") then
		writeLogfile(3, "getDateTimeOriginal():	dateTimeDigitizedISO8601 found \n")
		srcDateTimeISO8601 	= srcPhoto:getRawMetadata("dateTimeDigitizedISO8601")
		srcDateTime 		= PSLrUtilities.iso8601ToTime(srcDateTimeISO8601)
		writeLogfile(3, string.format("	dateTimeDigitizedISO8601: %s (%s)\n", srcDateTimeISO8601, LrDate.timeToUserFormat(srcDateTime, "%Y-%m-%d %H:%M:%S", false)))
	elseif srcPhoto:getFormattedMetadata("dateCreated") and srcPhoto:getFormattedMetadata("dateCreated") ~= '' then
		writeLogfile(3, "getDateTimeOriginal():	dateCreated found \n")
		srcDateTimeISO8601 	= srcPhoto:getFormattedMetadata("dateCreated")
		srcDateTime 		= PSLrUtilities.iso8601ToTime(srcDateTimeISO8601)
		writeLogfile(3, string.format("	dateCreated: %s (%s)\n", srcDateTimeISO8601, LrDate.timeToUserFormat(srcDateTime, "%Y-%m-%d %H:%M:%S", false)))
	end

	-- if nothing found in metadata of srcPhoto: take the fileCreationDate
	if not srcDateTime or srcDateTime < 0 then
		local srcFilename = ifnil(srcPhoto:getRawMetadata("path"), "")
		local fileAttr = LrFileUtils.fileAttributes(srcFilename)

		if fileAttr["fileCreationDate"] then
			srcDateTime = fileAttr["fileCreationDate"]
			writeLogfile(3, "	fileCreationDate: " .. LrDate.timeToUserFormat(srcDateTime, "%Y-%m-%d %H:%M:%S", false ) .. "\n")
		else
			srcDateTime = LrDate.currentTime()
			writeLogfile(3, string.format("	no date found for %s, using current date: %s\n",
										 srcFilename, LrDate.timeToUserFormat(srcDateTime, "%Y-%m-%d %H:%M:%S", false)))
		end
	end
	return LrDate.timeToPosixDate(srcDateTime), isOrigDateTime
end

---------------------- Get Publish Path --------------------------------------------------
-- function getPublishPath(srcPhoto, dstFilename, exportParams, dstRoot)
-- 	return relative local path of the srcPhoto and destination path of the rendered photo: remotePath = dstRoot + (localpath - srcRoot),
--	returns:
-- 		localRelativePath 	- relative local path as unix-path or '' on error
-- 		remoteAbsPath 		- absolute remote path as unix-path or '' on error
function PSLrUtilities.getPublishPath(srcPhoto, dstFilename, exportParams, dstRoot)
	local srcPhotoPath 			= srcPhoto:getRawMetadata('path')
	local srcPhotoDir 			= PSLrUtilities.parent(srcPhotoPath)
	local srcPhotoExtension 	= PSLrUtilities.extension(srcPhotoPath)

	local localRenderedPath 	= PSLrUtilities.child(srcPhotoDir, dstFilename)
	local renderedExtension 	= PSLrUtilities.extension(dstFilename)

	local localRelativePath
	local remoteAbsPath

	-- if is virtual copy: add copyName (if existing) as suffix to filename (to make the filename unique)
	--    if no copyName set, use last 3 digits of photo uuid
	if srcPhoto:getRawMetadata('isVirtualCopy') then
		local vcSuffix =  srcPhoto:getFormattedMetadata('copyName')
		if not vcSuffix or vcSuffix == '' then vcSuffix = string.sub(srcPhoto:getRawMetadata('uuid'), -3) end

		localRenderedPath = PSLrUtilities.addExtension(PSLrUtilities.removeExtension(localRenderedPath) .. '-' .. vcSuffix,	renderedExtension)
		writeLogfile(4, 'isVirtualCopy: new localRenderedPath is: ' .. localRenderedPath .. '"\n')
	end

	-- if original and rendered photo extensions are different and 'RAW+JPG to same album' is set, ...
	if not srcPhoto:getRawMetadata("isVideo") and exportParams.RAWandJPG and (string.lower(srcPhotoExtension) ~= string.lower(renderedExtension)) then
		-- then append original extension to photoname (e.g. '_rw2.jpg')
		localRenderedPath = PSLrUtilities.addExtension(
								PSLrUtilities.removeExtension(localRenderedPath) .. '_' .. srcPhotoExtension, renderedExtension)
		writeLogfile(4, 'different extentions and RAW+JPG set: new localRenderedPath is: ' .. localRenderedPath .. '"\n')
	end

	if exportParams.copyTree then
		-- check if srcPhotoPath is under srcRoot, otherwise we cannot generate a relative path
		if string.find(srcPhotoPath, exportParams.srcRoot, 1, true) ~= 1 then
			writeLogfile(3, string.format("getPublishPath(photoPath='%s', renderedExtension='%s', copyMode='%s', dstRoot='%s')\n\t\t\t\t    ERROR: srcPhotoPath '%s' is not under srcRoot '%s'\n",
					srcPhotoPath, renderedExtension, iif(exportParams.copyTree, 'Tree', 'Flat'), dstRoot,
					srcPhotoPath, exportParams.srcRoot))
			return '', ''
		end
		localRelativePath =	string.gsub(PSLrUtilities.makeRelative(localRenderedPath, exportParams.srcRoot), "\\", "/")
		-- localRelativePath =	string.gsub(LrPathUtils.makeRelative(localRenderedPath, exportParams.srcRoot), "\\", "/")
	else
		localRelativePath =	PSLrUtilities.leafName(localRenderedPath)
	end
	remoteAbsPath = iif(dstRoot ~= '', dstRoot .. '/' .. localRelativePath, localRelativePath)
	writeLogfile(3, string.format("getPublishPath(photoPath='%s', renderedExtension='%s', copyMode='%s', dstRoot='%s')\n\t\t\t\t    returns localRelativePath='%s', remoteAbsPath='%s'\n",
					srcPhotoPath, renderedExtension, iif(exportParams.copyTree, 'Tree', 'Flat'), dstRoot,
					localRelativePath, remoteAbsPath))
	return localRelativePath, remoteAbsPath
end

---------------------- getCollectionPath --------------------------------------------------
-- getCollectionPath(collection)
-- 	return collection hierarchy path of a (Published) Collection by recursively traversing the collection and all of its parents
--  returns a path like: <CollectionSetName>/<CollectionSetName>/.../>CollectionName>
function PSLrUtilities.getCollectionPath(collection)
	local parentCollectionSet
	local collectionPath

	if not collection then return '' end

	-- Build the directory path by recursively traversing the parent collection sets and prepend each directory
	collectionPath	= collection:getName()
	parentCollectionSet  = collection:getParent()
	while parentCollectionSet do
		collectionPath = mkLegalFilename(parentCollectionSet:getName()) .. "/" .. collectionPath
		parentCollectionSet  = parentCollectionSet:getParent()
	end
	writeLogfile(4, string.format("getCollectionPath(%s) returns %s\n", collection:getName(), collectionPath))

	return normalizeDirname(collectionPath)
end


---------------------- getCollectionUploadPath --------------------------------------------------
-- getCollectionUploadPath(publishedCollection)
-- 	return the target album path of a PSUpload Published Collection by recursively traversing the collection and all of its parents
function PSLrUtilities.getCollectionUploadPath(publishedCollection)
	local parentCollectionSet
	local collectionPath

	-- Build the directory path by recursively traversing the parent collection sets and prepend each directory
	if publishedCollection:type() == 'LrPublishedCollection' then
		local collectionSettings = publishedCollection:getCollectionInfoSummary().collectionSettings
		collectionPath 	= ifnil(collectionSettings.dstRoot, '')
	else
		local collectionSetSettings = publishedCollection:getCollectionSetInfoSummary().collectionSettings
		collectionPath 	= ifnil(collectionSetSettings.baseDir, '')
	end

	parentCollectionSet  = publishedCollection:getParent()
	while parentCollectionSet do
		local parentSettings = parentCollectionSet:getCollectionSetInfoSummary().collectionSettings
		if parentSettings and ifnil(normalizeDirname(parentSettings.baseDir), '') ~= '' then
			collectionPath = normalizeDirname(parentSettings.baseDir) .. "/" .. collectionPath
		end
		parentCollectionSet  = parentCollectionSet:getParent()
	end
	writeLogfile(4, "getCollectionUploadPath() returns '" .. collectionPath .. "'\n")

	return normalizeDirname(collectionPath)
end

---------------------- isDynamicAlbumPath --------------------------------------------------
-- isDynamicAlbumPath(path)
-- 	return true if album path contains metadata placeholders
function PSLrUtilities.isDynamicAlbumPath(path)
	if (path and string.find(path, "{", 1, true)) then
		return true
	end
	return false
end

--------------------------------------------------------------------------------------------
-- evaluatePathOrFilename(path, srcPhoto, type, publishedCollection)
-- 	Substitute metadata placeholders in a placeholder string by actual values from the photo.
-- 	If type = filename or dir, sanitize the resulting directory path.
-- 	Params:
-- 		path		- the placeholder string
-- 		srcPhoto	- LrPhoto of the belonging photo
-- 		type		- filename, path or tag (e.g.location tag)
-- 		publishedCollection	- publishedCollection params
--	Metadata placeholders look in general like: {<category>:<type> <options>|<defaultValue_or_mandatory>}
--	'?' stands for mandatory, no default available.
--	- unrecognized placeholders will be left unchanged, they might be intended path components
--	- undefined mandatory metadata will be substituted by ?
--	- undefined optional metadata will be substituted by their default or '' if no default
function PSLrUtilities.evaluatePlaceholderString(path, srcPhoto, type, publishedCollection)
	local pathOrig = path

	writeLogfile(4, string.format("evaluatePlaceholderString(photo='%s', path='%s', type='%s')\n", srcPhoto:getFormattedMetadata('fileName'), ifnil(pathOrig, '<Nil>'), type))

	if (not path or not string.find(path, "{", 1, true)) then
		return iif(type ~= 'tag', normalizeDirname(path), path)
	end

	if 	type == 'filename'
	and (string.find(path, "/", 1, true) or string.find(path, "\\", 1, true)) then
		writeLogfile(3, string.format("evaluatePlaceholderString: filename '%s' must not contain / or \\ \n", path))
		return '?'
	end

	-- get capture date, if required
	if string.find(path, "{Date", 1, true) then
		local srcPhotoDate = LrDate.timeFromPosixDate(PSLrUtilities.getDateTimeOriginal(srcPhoto))

		-- substitute date tokens: {Date <formatString>}
		path = string.gsub (path, '({Date[^}]*})', function(dateParams)
				local dateFormat, dataDefault = string.match(dateParams, "{Date%s*(.*)|(.*)}")
				if not dateFormat then
					dateFormat = string.match(dateParams, "{Date%s(.*)}")
				end
				local dateString = LrDate.timeToUserFormat(ifnil(srcPhotoDate, 0), dateFormat, false)

				writeLogfile(4, string.format("evaluatePlaceholderString: date format '%s' --> '%s'\n", ifnil(dateFormat, '<Nil>'), ifnil(dateString, '<Nil>')))
				return iif(ifnil(dateString, '') ~= '',  dateString, ifnil(dataDefault, ''))
			end);
	end

	-- get formatted metadata, if required
	if string.find(path, "{LrFM:", 1, true) then
		local srcPhotoFMetadata = srcPhoto:getFormattedMetadata()

    	-- substitute Lr Formatted Metadata tokens: {LrFM:<key>} or {LrFM:<key> <extract pattern>}, only string, number or boolean type allowed
    	path = string.gsub (path, '({LrFM:[^}]*})', function(metadataParam)
    			local metadataNameAndPattern, dataDefault = string.match(metadataParam, "{LrFM:(.*)|(.*)}")
    			if not metadataNameAndPattern then
    				metadataNameAndPattern = string.match(metadataParam, "{LrFM:(.*)}")
    			end
    			local metadataName, metadataPattern = string.match(metadataNameAndPattern, "(%w+)%s+(.*)")
    			if not metadataName then
    				metadataName = metadataNameAndPattern
    			end

    			local metadataString = ifnil(srcPhotoFMetadata[metadataName], '')
    			local metadataStringExtracted = metadataString
    			if metadataString == '' then
    				metadataStringExtracted = ifnil(dataDefault, '')
    			else
    				if metadataPattern then
    					metadataStringExtracted = string.match(metadataString, metadataPattern)
    				end
					if not metadataStringExtracted then
  						metadataStringExtracted = ifnil(dataDefault, '')
    				else
    					metadataStringExtracted = mkLegalFilename(metadataStringExtracted)
    				end
    			end
    			writeLogfile(4, string.format("evaluatePlaceholderString: LrFM:%s='%s', pattern='%s' --> '%s'\n", ifnil(metadataName, '<Nil>'), ifnil(metadataString, '<Nil>'), ifnil(metadataPattern, '<Nil>'), metadataStringExtracted))
    			return metadataStringExtracted
    		end);
	end

	-- get raw metadata, if required
	if string.find(path, "{LrRM:", 1, true) then
		local srcPhotoRMetadata = srcPhoto:getRawMetadata()

    	-- substitute Lr RAW Metadata tokens: {LrRM:<key>} or {LrRM:<key> <extract pattern>}, only string, number or boolean type allowed
    	path = string.gsub (path, '({LrRM:[^}]*})', function(metadataParam)
    			local metadataNameAndPattern, dataDefault = string.match(metadataParam, "{LrRM:(.*)|(.*)}")
    			if not metadataNameAndPattern then
    				metadataNameAndPattern = string.match(metadataParam, "{LrRM:(.*)}")
    			end
    			local metadataName, metadataPattern = string.match(metadataNameAndPattern, "(%w+)%s+(.*)")
    			if not metadataName then
    				metadataName = metadataNameAndPattern
    			end

    			local metadataString = ifnil(srcPhotoRMetadata[metadataName], '')
    			local metadataStringExtracted = metadataString
    			if metadataString == '' then
    				metadataStringExtracted = ifnil(dataDefault, '')
    			else
    				if metadataPattern then
    					metadataStringExtracted = string.match(metadataString, metadataPattern)
    				end
					if not metadataStringExtracted then
  						metadataStringExtracted = ifnil(dataDefault, '')
    				else
    					metadataStringExtracted = mkLegalFilename(metadataStringExtracted)
    				end
    			end
    			writeLogfile(4, string.format("evaluatePlaceholderString: LrRM:%s='%s', pattern='%s' --> '%s'\n", ifnil(metadataName, '<Nil>'), ifnil(metadataString, '<Nil>'), ifnil(metadataPattern, '<Nil>'), metadataStringExtracted))
    			return metadataStringExtracted
    		end);
	end

	-- get pathname, if required
	if string.find(path, "{Path:", 1, true) then
		local srcPhotoPath = srcPhoto:getRawMetadata('path')

    	-- substitute Pathname tokens: {Path:<level>} or {Path:<key> <extract pattern>}to the (extract of the) <level>st subdir name of the path
    	path = string.gsub (path, '({Path:[^}]*})', function(pathParam)
    			local pathLevelAndPattern, dataDefault = string.match(pathParam, "{Path:(.*)|(.*)}")
    			if not pathLevelAndPattern then
    				pathLevelAndPattern = string.match(pathParam, "{Path:(.*)}")
    			end
    			local pathLevel, pathPattern = string.match(pathLevelAndPattern, "(%d+)%s+(.*)")
    			if not pathLevel then
    				pathLevel = pathLevelAndPattern
    			end
    			pathLevel = tonumber(pathLevel)

    			local pathDirnames = split(normalizeDirname(srcPhotoPath), '/')
    			local pathLevelString = iif(pathDirnames and pathLevel < #pathDirnames and ifnil(pathDirnames[pathLevel], '') ~= '', pathDirnames and pathDirnames[pathLevel], '')
    			local pathLevelExtracted = pathLevelString
    			if pathLevelString == '' then
    				pathLevelExtracted = ifnil(dataDefault, '')
    			else
    				if pathPattern then
    					pathLevelExtracted = string.match(pathLevelString, pathPattern)
    				end
  					if not pathLevelExtracted then
  						pathLevelExtracted = ifnil(dataDefault, '')
    				else
    					pathLevelExtracted = mkLegalFilename(pathLevelExtracted)
    				end
    			end
    			writeLogfile(4, string.format("evaluatePlaceholderString: {Path %d}('%s')='%s', pattern='%s' --> '%s'\n", pathLevel, srcPhotoPath, ifnil(pathLevelString, '<Nil>'), ifnil(pathPattern, '<Nil>'), pathLevelExtracted))
    			return pathLevelExtracted
    		end);
	end

	local substituteCollectionNameOrPath = function(collectionPath, category)
		return function(contCollParam)
			local dataTypeAndPattern, dataDefault = string.match(contCollParam, string.format('{%s:(.*)|(.*)}', category))
			if not dataTypeAndPattern then
				dataTypeAndPattern = string.match(contCollParam, string.format('{%s:(.*)}',category))
			end
			local dataType, dataPattern = string.match(dataTypeAndPattern, '(%w+)%s+(.*)')
			if not dataType then
				dataType = dataTypeAndPattern
			end

			writeLogfile(4, string.format("substituteCollectionNameOrPath: '%s'--> type='%s', pattern='%s', default='%s'\n",
											ifnil(contCollParam, '<Nil>'), ifnil(dataType, '<Nil>'), ifnil(dataPattern, '<Nil>'), ifnil(dataDefault, '<Nil>')))

			if not dataType or not string.find('name,path', dataType, 1, true) then
				writeLogfile(3, string.format("substituteCollectionNameOrPath:  '%s': type='%s' not valid  --> '%s' \n", ifnil(contCollParam, '<Nil>'), ifnil(dataType, '<Nil>'), contCollParam))
				return contCollParam
			end

			if not collectionPath or not collectionPath[1] then
				writeLogfile(3, string.format("substituteCollectionNameOrPath:  '%s': no collections  --> '' \n", ifnil(contCollParam, '<Nil>')))
				return ifnil(dataDefault,'')
			end

			for i = 1, #collectionPath do
				local dataString

				if dataType == 'name' then
					local parents, leaf = string.match(collectionPath[i], "(.*)/([^/]+)")
					if not parents then leaf = collectionPath[i] end
					dataString = leaf
				else
					dataString = collectionPath[i]
				end

				local dataStringExtracted = (dataPattern and string.match(dataString, dataPattern)) or (not dataPattern and dataString)

				if not dataStringExtracted then
					writeLogfile(3, string.format("substituteCollectionNameOrPath: '%s' collection '%s' --> no match\n", ifnil(contCollParam, '<Nil>'), collectionPath[i]))
				else
					writeLogfile(3, string.format("substituteCollectionNameOrPath: '%s' collection '%s'  --> '%s' \n", ifnil(contCollParam, '<Nil>'), collectionPath[i], ifnil(dataStringExtracted, '')))
					return dataStringExtracted
				end
			end
			writeLogfile(3, string.format("substituteCollectionNameOrPath:  %s: no matching collection, defaulting to  --> '%s' \n", ifnil(contCollParam, '<Nil>'), ifnil(dataDefault,'')))
			return ifnil(dataDefault,'')
		end
	end

	-- get contained collections, if required
	if string.find(path, "{LrCC:", 1, true) then
		local srcPhotoContainedCollection = srcPhoto:getContainedCollections()
		local containedCollectionPath = {}

		for i = 1, #srcPhotoContainedCollection do
			containedCollectionPath[i] = PSLrUtilities.getCollectionPath(srcPhotoContainedCollection[i])
		end

		-- substitute Lr contained collection name or path: {LrCC:<name>|<path> <filter>}
		path = string.gsub (path, '({LrCC:[^}]*})', substituteCollectionNameOrPath(containedCollectionPath, 'LrCC'));
	end

	-- get published collections, if required
	if string.find(path, "{LrPC:", 1, true) then
		local publishedCollectionPath = {PSLrUtilities.getCollectionPath(publishedCollection)}

		-- substitute Lr published collection name or path: {LrPC:<name>|<path> <filter>}
		path = string.gsub (path, '({LrPC:[^}]*})', substituteCollectionNameOrPath(publishedCollectionPath, 'LrPC'));
	end

	if 	type == 'filename'	then
		path = PSLrUtilities.addExtension(path, PSLrUtilities.extension(srcPhoto:getFormattedMetadata('fileName')))
	end
	if type ~= 'tag' then
		path = normalizeDirname(path)
	end
	writeLogfile(3, string.format("evaluatePlaceholderString(photo='%s', path='%s', type='%s') --> '%s' \n", srcPhoto:getFormattedMetadata('fileName'), ifnil(pathOrig, '<Nil>'), type, path))

	return path
end

--------------------------------------------------------------------------------------------
-- getPublishServiceByName(publishServiceName)
--   returns the LrPublishService  of the given name
function PSLrUtilities.getPublishServiceByName(publishServiceName)
	local activeCatalog = LrApplication.activeCatalog()
	local publishServices = activeCatalog:getPublishServices(_PLUGIN.id)

    for i = 1, #publishServices	do
    	if publishServices[i]:getName() == publishServiceName then
    		return publishServices[i]
    	end
	end

	return nil
end

-- ###########################################################
-- Lr Keyword cache
-- ###########################################################

--------------------------------------------------------------------------------------------
-- keywordCache = {
--     keywordName1 = {
--         keywordPath11 = keywordObject,
--         keywordPath12 = keywordObject
--     },
--     keywordName2 = {
--         keywordPath21 = keywordObject,
--         keywordPath22 = keywordObject
--     }
-- }

local keywordCache =  {}

--------------------------------------------------------------------------------------------
-- keywordCacheClear()
function PSLrUtilities.keywordCacheClear()
    keywordCache = {}
end
--------------------------------------------------------------------------------------------
-- keywordCacheAdd(keywordPath, keywordObject)
function PSLrUtilities.keywordCacheAdd(keywordPath, keywordObject)
    local keywordHierarchy = split(keywordPath, '|') or {}
    local keywordName = keywordHierarchy[#keywordHierarchy]

    if keywordCache[keywordName] == nil then
        keywordCache[keywordName] = {}
    end

    keywordCache[keywordName][keywordPath] = keywordObject
end

--------------------------------------------------------------------------------------------
-- keywordCacheFind(keywordName, keywordPath)
function PSLrUtilities.keywordCacheFind(keywordName, keywordPath)
    local keywordNameEntry = keywordCache[keywordName]

    if keywordNameEntry == nil then
        writeLogfile(5, string.format("keywordCacheFind('%s'/'%s') not found\n", keywordName, ifnil(keywordPath, '')))
        return nil
    end

    -- if path was given, return object matching the path else return object of first path
    if keywordPath then
        writeLogfile(5, string.format("keywordCacheFind('%s'/'%s') found %s keyword\n", keywordName, keywordPath, iif(keywordNameEntry[keywordPath], 'a', 'no')))
        return keywordNameEntry[keywordPath]
    else
        for path, object in pairs(keywordNameEntry) do
            writeLogfile(5, string.format("keywordCacheFind('%s') found keyword at %s\n", keywordName, path))
            return object
        end
    end
end

--------------------------------------------------------------------------------------------
-- keywordCacheCreate()
--   create a cache of all Lr Keywords, do a width-first ordering
function PSLrUtilities.keywordCacheCreate()
	local catalog = LrApplication.activeCatalog()
    -- build a list of lists for the width-first search: start with highest keyword list
    local keywordListList = {}
    table.insert(keywordListList, {folder = '', list = catalog:getKeywords()})
    local listIndex = 0

    PSLrUtilities.keywordCacheClear()

    while true do
        listIndex = listIndex + 1
        if listIndex > #keywordListList then
            writeTableLogfile(5, "keywordCache", keywordCache)
            return
        end
        local keywordFolder = keywordListList[listIndex].folder
        local keywordList = keywordListList[listIndex].list
        for _, keyword in pairs(keywordList) do
            local keywordName = keyword:getName()
            local keywordPath = keywordFolder .. keywordName
            PSLrUtilities.keywordCacheAdd(keywordPath, keyword)
            writeLogfile(5, string.format("keywordCacheCreate(): adding: '%s'/'%s'\n", keywordName, keywordPath))

            local keywordChildren = keyword:getChildren()
            if keywordChildren and #keywordChildren > 0 then
                table.insert(keywordListList, { folder = keywordPath .. '|', list = keywordChildren})
            end
        end

        -- just to be sure to not recurse infinitely
        if listIndex > 10000 then return end
    end

end

--------------------------------------------------------------------------------------------
-- getKeywordByPath(keywordPath, createIfMissing, includeOnExport)
--   returns the LrKeyword id of the given keyword path, create path if createIfMissing is set
function PSLrUtilities.getKeywordByPath(keywordPath, createIfMissing, includeOnExport)
	local catalog = LrApplication.activeCatalog()
	local keywordHierarchy = split(keywordPath, '|') or {}
	local keyword, parentKeyword, checkKeywords = nil, nil, catalog:getKeywords()

	for i = 1, #keywordHierarchy do
		keyword = nil
		for j = 1, #checkKeywords do
			if checkKeywords[j]:getName() == keywordHierarchy[i] then
				keyword = checkKeywords[j]
				break
			end
		end

		if not keyword and not createIfMissing then
			writeLogfile(3, string.format("getKeywordByPath('%s', create: %s, include: %s): '%s' does not exist, returning nil\n",
											keywordPath, tostring(ifnil(createIfMissing, '<nil>')), tostring(ifnil(includeOnExport, '<nil>')), keywordHierarchy[i]))
			return nil
		elseif not keyword and createIfMissing then
			writeLogfile(3, string.format("getKeywordByPath('%s', create: %s, include: %s): creating missing '%s'\n",
											keywordPath, tostring(ifnil(createIfMissing, '<nil>')), tostring(ifnil(includeOnExport, '<nil>')), keywordHierarchy[i]))
    		catalog:withWriteAccessDo(
    			'getKeywordByPath', function(context)
					keyword = catalog:createKeyword(keywordHierarchy[i], {}, true, parentKeyword, true)
					-- setAttributes should work here, but doesn't
					-- keyword:setAttributes({includeOnExport = ifnil(includeOnExport, false)})
				end,
				{timeout=5})

        	if keyword then
            	LrApplication.activeCatalog():withWriteAccessDo(
            		'getKeywordByPath',
            		function(context)
            			keyword:setAttributes({includeOnExport = ifnil(includeOnExport, false)})
            		end,
            		{timeout=5}
            	)
        	end

		end

		parentKeyword = keyword
		checkKeywords = keyword and keyword:getChildren()
	end

	writeLogfile(4, string.format("getKeywordByPath('%s', create: %s, include: %s) returns keyword id %d\n",
									keywordPath, tostring(ifnil(createIfMissing, '<nil>')), tostring(ifnil(includeOnExport, '<nil>')), keyword and keyword.localIdentifier))
	return keyword and keyword.localIdentifier, keyword
end

--------------------------------------------------------------------------------------------
-- getKeywordPhotos(keywordId)
-- returns the list of photos belonging to the given keyword
function PSLrUtilities.getKeywordPhotos(keywordId)
	local catalog = LrApplication.activeCatalog()
	local keywords = catalog:getKeywordsByLocalId( { keywordId } )

	if not keywords or not keywords[1] then
		return nil
	end

	return keywords[1]:getPhotos()
end

--------------------------------------------------------------------------------------------
-- addKeywordSynonyms(keywordId, synonyms)
-- adds a list of synonyms to a keyword
function PSLrUtilities.addKeywordSynonyms(keywordId, synonyms)
	local catalog = LrApplication.activeCatalog()
	local keywords = catalog:getKeywordsByLocalId( { keywordId } )

	if not keywords or not keywords[1] then
		return false
	end

	local keyword = keywords[1]
	local keywordSynonyms = keyword:getSynonyms()
	local foundNewSynonyms = false

	for i = 1, #synonyms do
		if not findInStringTable(keywordSynonyms, synonyms[i]) then
			writeLogfile(3, string.format("addKeywordSynonyms('%s', '%s'): done \n", keyword:getName(), synonyms[i]))
			table.insert(keywordSynonyms, synonyms[i])
			foundNewSynonyms = true
		end
	end

	if foundNewSynonyms then
    	catalog:withWriteAccessDo(
    		'AddShareUrl to SharedAlbumKeyword ',
    		function(context)
    			keyword:setAttributes({synonyms = keywordSynonyms})
    		end,
    		{timeout=5}
    	)
	end

	return true
end

--------------------------------------------------------------------------------------------
-- removeKeywordSynonyms(keywordId, synonyms, isPattern)
-- remove a list of synonym patterns from a keyword
function PSLrUtilities.removeKeywordSynonyms(keywordId, synonyms, isPattern)
	local catalog = LrApplication.activeCatalog()
	local keywords = catalog:getKeywordsByLocalId( { keywordId } )

	if not keywords or not keywords[1] then
		return false
	end

	local keyword = keywords[1]
	local keywordSynonyms = keyword:getSynonyms()
	local synonymsRemoved = false

	for i = #keywordSynonyms, 1, -1 do
		for j = 1, #synonyms do
    		if string.find(keywordSynonyms[i], synonyms[j], 1, not ifnil(isPattern, false)) then
				writeLogfile(3, string.format("removeKeywordSynonyms('%s', '%s'): removing synonym '%s'\n", keyword:getName(), synonyms[j], keywordSynonyms[i]))
    			table.remove(keywordSynonyms, i)
    			synonymsRemoved = true
    			break
    		end
		end
	end

	if synonymsRemoved then
    	catalog:withWriteAccessDo(
    		'Remove Keyword Synonyms',
    		function(context)
    			keyword:setAttributes({synonyms = keywordSynonyms})
    		end,
    		{timeout=5}
    	)
	end
	return true
end

--------------------------------------------------------------------------------------------
-- replaceKeywordSynonyms(keywordId, oldSynonyms, newSynonyms)
-- replace a list of synonym patterns for a keyword
function PSLrUtilities.replaceKeywordSynonyms(keywordId, oldSynonyms, newSynonyms)
	local catalog = LrApplication.activeCatalog()
	local keywords = catalog:getKeywordsByLocalId( { keywordId } )

	if not keywords or not keywords[1] then
		return false
	end

	local keyword = keywords[1]
	local keywordSynonyms = keyword:getSynonyms()
	local synonymsReplaced = false

	for i = 1, #oldSynonyms do
		local oldSynonymFound, oldSynonymReplaced = false, false
		for j = #keywordSynonyms, 1, -1 do
			local foundSynonym = string.match(keywordSynonyms[j], oldSynonyms[i])
    		if foundSynonym then
    			oldSynonymFound = true
    			if foundSynonym ~= newSynonyms[i] then
					writeLogfile(3, string.format("replaceKeywordSynonyms('%s', '%s'): replacing synonym '%s' by '%s'\n", keyword:getName(), oldSynonyms[i], keywordSynonyms[j], newSynonyms[i]))
    				table.remove(keywordSynonyms, j)
    				table.insert(keywordSynonyms, newSynonyms[i])
    				oldSynonymReplaced = true
    				synonymsReplaced = true
    			end
    			break
    		end
		end
		if not oldSynonymFound then
			writeLogfile(3, string.format("replaceKeywordSynonyms('%s', '%s'): adding synonym '%s'\n", keyword:getName(), oldSynonyms[i], newSynonyms[i]))
			table.insert(keywordSynonyms, newSynonyms[i])
			synonymsReplaced = true
		end
	end

	if synonymsReplaced then
    	catalog:withWriteAccessDo(
    		'Replace Keyword Synonyms',
    		function(context)
    			keyword:setAttributes({synonyms = keywordSynonyms})
    		end,
    		{timeout=5}
    	)
	end
	return true
end

--------------------------------------------------------------------------------------------
-- renameKeyword(keywordId, newKeywordName)
function PSLrUtilities.renameKeyword(keywordId, newKeywordName)
	local catalog = LrApplication.activeCatalog()
	local keywords = catalog:getKeywordsByLocalId( { keywordId } )

	if not keywords or not keywords[1] then
		return false
	end

	local keyword = keywords[1]
	local oldKeywordName = keyword:getName()
	if newKeywordName == oldKeywordName then return true end

--	local keywordAttributes = keyword:getAttributes()

	catalog:withWriteAccessDo(
    	'RenameKeywordById',
    	function(context)
    		keyword:setAttributes({keywordName = newKeywordName})
    	end,
    	{timeout=5}
    )

	return true
end

--------------------------------------------------------------------------------------------
-- deleteKeyword(keywordId, keywordPath)
function PSLrUtilities.deleteKeyword(keywordId, keywordPath)
	-- there is no API to remove a keyword from catalog
	writeLogfile(2, string.format("deleteKeyword('%s'/%d) not supported by Lr API!\n", keywordPath, keywordId))
	return true
end

--------------------------------------------------------------------------------------------
-- getPhotoKeywordObjects(srcPhoto, keywordNameTable)
-- returns the keyword objects belonging to the keywords in the keywordTable
-- will only return exportable leaf keywords (synonyms and parent keywords are not returned)
function PSLrUtilities.getPhotoKeywordObjects(srcPhoto, keywordNameTable)
	-- get all leaf keywords
	local keywords = srcPhoto:getRawMetadata("keywords")
	local keywordsFound, nFound = {}, 0

	for i = 1, #keywords do
		local found = false

		if keywords[i]:getAttributes().includeOnExport then
    		for j = 1, #keywordNameTable do
    			if keywords[i]:getName() == keywordNameTable[j] then
    				found = true
    				break
    			end
    		end
    		if found then
    			nFound = nFound + 1
    			keywordsFound[nFound] = keywords[i]
    		end
		end
	end

	writeLogfile(3, string.format("getPhotoKeywordObjects(%s, '%s') returns %d leaf keyword object\n",
									srcPhoto:getRawMetadata('path'), table.concat(keywordNameTable, ','), nFound))
	return keywordsFound
end

--------------------------------------------------------------------------------------------
-- addPhotoKeyword(srcPhoto, keywordId)
function PSLrUtilities.addPhotoKeyword(srcPhoto, keywordId)
	local catalog = LrApplication.activeCatalog()
	local keywords = catalog:getKeywordsByLocalId( { keywordId } )

	if not keywords or not keywords[1] then
		return true
	end

	LrApplication.activeCatalog():withWriteAccessDo(
		'AddPhotoKeyword',
		function(context)
			srcPhoto:addKeyword(keywords[1])
  		end,
		{timeout=5}
	)

	return true
end

--------------------------------------------------------------------------------------------
-- removePhotoKeyword(srcPhoto, keywordId)
function PSLrUtilities.removePhotoKeyword(srcPhoto, keywordId)
	local catalog = LrApplication.activeCatalog()
	local keywords = catalog:getKeywordsByLocalId( { keywordId } )

	if not keywords or not keywords[1] then
		return true
	end

	LrApplication.activeCatalog():withWriteAccessDo(
		'RemovePhotoKeyword',
		function(context)
			srcPhoto:removeKeyword(keywords[1])
  		end,
		{timeout=5}
	)

	return true
end

--------------------------------------------------------------------------------------------
-- createAndAddPhotoKeywordHierarchy(srcPhoto, keywordPath, keywordType, pubServiceName)
-- create (if not existing) a keyword hierarchy and add it to a photo.
-- keyword hierarchies look like: '{parentKeyword|}keyword
-- if no hierarchy is given (flat keyword): 
--      check if keyword exist anywhere and return it, 
--      else create a keyword under the Publish Collection's keyword hierarchy
function PSLrUtilities.createAndAddPhotoKeywordHierarchy(srcPhoto, keywordPath, keywordType, pubServiceName)
	local catalog = LrApplication.activeCatalog()
	local keywordHierarchy = split(keywordPath, '|') or {}
    local keywordName = keywordHierarchy[#keywordHierarchy]
	local keyword, parentKeyword = nil, nil

    -- ignore empty keywords (e.g. person tags w/o name)
    if keywordPath == '' then return end

	writeLogfile(3, string.format("createAndAddPhotoKeywordHierarchy('%s', '%s', '%s')\n", srcPhoto:getFormattedMetadata('fileName'), table.concat(keywordHierarchy, '->'), keywordType))

    -- if this is a flat keyword: check if it exists anywhere in the catalog's keyword hierarchy
    -- if so: return it else create it under the Published Collections 
    if #keywordHierarchy == 1 then
        keyword = PSLrUtilities.keywordCacheFind(keywordName)
        -- if keyword name wasn't found anywhere, then create it under the Published Collection's keyword path
        if keyword == nil then
            keywordHierarchy = {"Photo StatLr", "Imported Tags", pubServiceName, keywordName}
            keywordPath = table.concat(keywordHierarchy, '|')
        end

    -- if a keywordPath was given, look for exact this path
    else
        keyword = PSLrUtilities.keywordCacheFind(keywordName,keywordPath)
    end

    if not keyword then
        writeLogfile(4, string.format("createAndAddPhotoKeywordHierarchy('%s', new keywordPath: '%s')\n",
                            srcPhoto:getFormattedMetadata('fileName'), table.concat(keywordHierarchy, '->')))
        for i = 1, #keywordHierarchy do
            local keywordNameCurrent = keywordHierarchy[i]
            local keywordPathCurrent = table.concat({unpack(keywordHierarchy, 1, i)}, '|')
            -- only leaf objects get the IncludeOnExport flag
            local keywordIncludeOnExport = iif(i == #keywordHierarchy, true, false)
            keyword = PSLrUtilities.keywordCacheFind(keywordNameCurrent, keywordPathCurrent)
            if keyword == nil then
                writeLogfile(3, string.format("createAndAddPhotoKeywordHierarchy('%s', '%s'): add '%s'\n",
                                            srcPhoto:getFormattedMetadata('fileName'), table.concat(keywordHierarchy, '->'), keywordNameCurrent))
                keyword = catalog:createKeyword(keywordNameCurrent, {}, keywordIncludeOnExport, parentKeyword, true)

                -- Changing keyword type to person does not work in Lr6, maybe in later versions ...
                if keywordType == 'person' then
                    keyword:setAttributes({keywordType = 'person'})
                end
                if keyword then
                    PSLrUtilities.keywordCacheAdd(keywordPathCurrent, keyword)
                end
            end
            if keyword == nil then
                writeLogfile(1, string.format("createAndAddPhotoKeywordHierarchy('%s', '%s'): could not add '%s to '%s'\n",
                                            srcPhoto:getFormattedMetadata('fileName'), table.concat(keywordHierarchy, '->'), keywordNameCurrent, keywordPathCurrent))
                return
            end
            parentKeyword = keyword
        end
    end

	srcPhoto:addKeyword(keyword)
end

--------------------------------------------------------------------------------------------
-- getPhotoPluginMetaCommentInfo(srcPhoto)
function PSLrUtilities.getPhotoPluginMetaCommentInfo(srcPhoto)
	local commentInfo = {}

	commentInfo.commentCount	 	= tonumber(srcPhoto:getPropertyForPlugin(_PLUGIN, 'commentCount', nil, true))
	commentInfo.lastCommentDate 	= srcPhoto:getPropertyForPlugin(_PLUGIN, 'lastCommentDate', nil, true)
	commentInfo.lastCommentType 	= srcPhoto:getPropertyForPlugin(_PLUGIN, 'lastCommentType', nil, true)
	commentInfo.lastCommentSource 	= srcPhoto:getPropertyForPlugin(_PLUGIN, 'lastCommentSource', nil, true)
	commentInfo.lastCommentUrl 		= srcPhoto:getPropertyForPlugin(_PLUGIN, 'lastCommentUrl', nil, true)
	commentInfo.lastCommentAuthor 	= srcPhoto:getPropertyForPlugin(_PLUGIN, 'lastCommentAuthor', nil, true)
	commentInfo.lastCommentText 	= srcPhoto:getPropertyForPlugin(_PLUGIN, 'lastCommentText', nil, true)

	return commentInfo
end

--------------------------------------------------------------------------------------------
-- setPhotoPluginMetaCommentInfo(srcPhoto, commentInfo)
function PSLrUtilities.setPhotoPluginMetaCommentInfo(srcPhoto, commentInfo)
	local activeCatalog 	= LrApplication.activeCatalog()
	local currCommentInfo 	=  PSLrUtilities.getPhotoPluginMetaCommentInfo(srcPhoto)

	if 		commentInfo.commentCount 		~= currCommentInfo.commentCount
		or	commentInfo.lastCommentDate		~= currCommentInfo.lastCommentDate
		or	commentInfo.lastCommentType		~= currCommentInfo.lastCommentType
		or	commentInfo.lastCommentSource	~= currCommentInfo.lastCommentSource
		or	commentInfo.lastCommentUrl		~= currCommentInfo.lastCommentUrl
		or	commentInfo.lastCommentAuthor	~= currCommentInfo.lastCommentAuthor
		or	commentInfo.lastCommentText		~= currCommentInfo.lastCommentText
	then
		activeCatalog:withWriteAccessDo(
				'Update Plugin Metadata for Last Comment',
				function(context)
					srcPhoto:setPropertyForPlugin(_PLUGIN, 'commentCount', 		iif(ifnil(commentInfo.commentCount, 0) > 0, tostring(commentInfo.commentCount), nil))
					srcPhoto:setPropertyForPlugin(_PLUGIN, 'lastCommentDate', 	commentInfo.lastCommentDate)
					srcPhoto:setPropertyForPlugin(_PLUGIN, 'lastCommentType', 	commentInfo.lastCommentType)
					srcPhoto:setPropertyForPlugin(_PLUGIN, 'lastCommentSource', commentInfo.lastCommentSource)
					srcPhoto:setPropertyForPlugin(_PLUGIN, 'lastCommentUrl', 	commentInfo.lastCommentUrl)
					srcPhoto:setPropertyForPlugin(_PLUGIN, 'lastCommentAuthor', commentInfo.lastCommentAuthor)
					srcPhoto:setPropertyForPlugin(_PLUGIN, 'lastCommentText', 	commentInfo.lastCommentText)
				end,
				{timeout=5}
		)
		writeLogfile(3, string.format("setPhotoPluginMetaCommentInfo(%s): updated Comment Info to '%s/%s/%s/%s/%s/%s/%s'\n",
									srcPhoto:getRawMetadata('path'),
									commentInfo.commentCount, commentInfo.lastCommentDate, commentInfo.lastCommentType,
									commentInfo.lastCommentSource, commentInfo.lastCommentUrl, commentInfo.lastCommentAuthor, commentInfo.lastCommentText))
		return 1
	end

	return 0

end

--------------------------------------------------------------------------------------------
-- getPublishedPhotoByRemoteId(publishedCollection, remoteId)
function PSLrUtilities.getPublishedPhotoByRemoteId(publishedCollection, remoteId)
	local publishedPhotos = publishedCollection:getPublishedPhotos()
	for _, publishedPhoto in ipairs(publishedPhotos) do
		if publishedPhoto:getRemoteId() == remoteId then
			return publishedPhoto
		end
	end

	return nil
end

--------------------------------------------------------------------------------------------
-- addPublishedCollectionsOfPublishedCollectionSet(publishedCollectionSet, allPublishedCollections)
local function addPublishedCollectionsOfPublishedCollectionSet(publishedCollectionSet, allPublishedCollections)
	local publishedCollections = publishedCollectionSet:getChildCollections()
	local childPublishedCollectionSets = publishedCollectionSet:getChildCollectionSets()
	writeLogfile(3, string.format("addPublishedCollectionsOfPublishedCollectionSet: Published Collection Set '%s' has %d collections and %d collection sets\n",
									publishedCollectionSet:getName(), #publishedCollections, #childPublishedCollectionSets))

	for i = 1, #publishedCollections do
		local publishedCollection = publishedCollections[i]
		table.insert(allPublishedCollections, publishedCollection)
   		writeLogfile(3, string.format("addPublishedCollectionsOfPublishedCollectionSet: Published Collection '%s', total collections: %d\n", publishedCollection:getName(), #allPublishedCollections))
	end

	for i = 1, #childPublishedCollectionSets do
		addPublishedCollectionsOfPublishedCollectionSet(childPublishedCollectionSets[i], allPublishedCollections)
	end
end

--------------------------------------------------------------------------------------------
-- getPublishedCollections()
--  returns a list of all Published Collections of the given Publish Service
function PSLrUtilities.getPublishedCollections(publishService)
	local allPublishedCollections = {}

   	local publishedCollections = publishService:getChildCollections()
   	local publishedCollectionSets = publishService:getChildCollectionSets()

	writeLogfile(3, string.format("getPublishedCollections: Publish Service '%s' has %d collections and %d collection sets\n",
									publishService:getName(), #publishedCollections, #publishedCollectionSets))

	-- note all immediate published collections
	for j = 1, #publishedCollections do
		local publishedCollection = publishedCollections[j]

		table.insert(allPublishedCollections, publishedCollection)
		writeLogfile(3, string.format("getPublishedCollections: Publish Service '%s' -  Published collection '%s', total %d\n", publishService:getName(), publishedCollection:getName(), #allPublishedCollections))
	end

	--  note all Published Collections from all Published Collection Sets
	for j = 1, #publishedCollectionSets do
		local publishedCollectionSet = publishedCollectionSets[j]
		writeLogfile(2, string.format("getPublishedCollections: Publish Service '%s' -  Published Collection Set '%s'\n", publishService:getName(), publishedCollectionSet:getName()))
		addPublishedCollectionsOfPublishedCollectionSet(publishedCollectionSet, allPublishedCollections)
	end

	return allPublishedCollections

end

--------------------------------------------------------------------------------------------
-- getAllPublishedCollections()
--  returns a list of all Published Collections of all Publish Services
function PSLrUtilities.getAllPublishedCollections()
	writeLogfile(2, string.format("getAllPublishedCollections: starting\n"))
	local activeCatalog = LrApplication.activeCatalog()
	local publishServices = activeCatalog:getPublishServices(_PLUGIN.id)
	local allPublishedCollections = {}

	if not publishServices then
		writeLogfile(2, string.format("getAllPublishedCollections: No publish services found, done.\n"))
		return nil
	end

	writeLogfile(3, string.format("getAllPublishedCollections: found %d publish services\n", #publishServices))

	-- first: collect all published collection
    for i = 1, #publishServices	do
    	local publishedCollections = PSLrUtilities.getPublishedCollections(publishServices[i])
    	if publishedCollections then
    		for j = 1, #publishedCollections do
    			table.insert(allPublishedCollections, publishedCollections[j])
    		end
    	end
    end

   	writeLogfile(2, string.format("getAllPublishedCollections: Found %d Published Collections in %d Publish Services\n", #allPublishedCollections, #publishServices))

    return allPublishedCollections
end

--------------------------------------------------------------------------------------------
-- convertCollection(functionContext, publishedCollection)
function PSLrUtilities.convertCollection(functionContext, publishedCollection)
	local activeCatalog 	= LrApplication.activeCatalog()
	local publishedPhotos 	= publishedCollection:getPublishedPhotos()
	local nPhotos 			= #publishedPhotos
	local nConverted 		= 0
	local nProcessed 		= 0

	-- Set progress title.
	local progressScope = LrProgressScope(
								{
								 	title = LOC("$$$/PSUpload/Progress/ConvertCollection=Converting ^1 photos in collection '^2'", nPhotos, publishedCollection:getName()),
							 		functionContext = functionContext
							 	})

	for i = 1, nPhotos do
		if progressScope:isCanceled() then break end

		local pubPhoto = publishedPhotos[i]
		local srcPhoto = pubPhoto:getPhoto()

		progressScope:setCaption(LrPathUtils.leafName(srcPhoto:getRawMetadata("path")))

		-- check if backlink to the containing Published Collection must be adjusted
		if string.match(ifnil(pubPhoto:getRemoteUrl(), ''), '(%d+)') ~= tostring(publishedCollection.localIdentifier) then
   			nConverted = nConverted + 1
   			activeCatalog:withWriteAccessDo(
    				'Update Backlink',
    				function(context)
						pubPhoto:setRemoteUrl(tostring(publishedCollection.localIdentifier) .. '/' .. tostring(LrDate.currentTime()))
    				end,
    				{timeout=5}
    			)
   			writeLogfile(2, string.format("Convert( %s - %s / %s): converted to new format.\n",
											publishedCollection:getName(),
											srcPhoto:getRawMetadata('path'),
											pubPhoto:getRemoteId()))
		else
			writeLogfile(2, string.format("Convert( %s - %s / %s): already converted, lastEdited %s, lastPublished %s.\n",
											publishedCollection:getName(),
											srcPhoto:getRawMetadata('path'),
											pubPhoto:getRemoteId(),
											LrDate.timeToUserFormat(srcPhoto:getRawMetadata('lastEditTime'), 			'%Y-%m-%d %H:%M:%S', false),
											LrDate.timeToUserFormat(tonumber(string.match(pubPhoto:getRemoteUrl(), '%d+/(%d+)')), 	'%Y-%m-%d %H:%M:%S', false)
										))
		end
		nProcessed = i
		progressScope:setPortionComplete(nProcessed, nPhotos)
	end
	progressScope:done()

	return nPhotos, nProcessed, nConverted
end

--------------------------------------------------------------------------------------------
-- convertAllPhotos()
function PSLrUtilities.convertAllPhotos(functionContext)
	local allPublishedCollections

	writeLogfile(2, string.format("ConvertAllPhotos: starting %s functionContext\n", iif(functionContext, 'with', 'without')))

	if functionContext then
		LrDialogs.attachErrorDialogToFunctionContext(functionContext)
		functionContext:addOperationTitleForError("Photo StatLr: That does it, I'm leaving!")
		functionContext:addCleanupHandler(PSLrUtilities.printError)
	end

	-- first: collect all published collection
    allPublishedCollections = PSLrUtilities.getAllPublishedCollections()

	local startTime = LrDate.currentTime()

	-- now convert them
	local progressScope = LrProgressScope(
								{ 	title = LOC("$$$/PSUpload/Progress/ConvertAll=Photo StatLr: Converting all ^1 collections", #allPublishedCollections),
							 		functionContext = functionContext
							 	})

	local nPhotosTotal, nProcessedTotal, nConvertedTotal = 0, 0, 0

	for i = 1, #allPublishedCollections do
		if progressScope:isCanceled() then break end

		---@diagnostic disable-next-line: need-check-nil
		progressScope:setCaption(allPublishedCollections[i]:getName())

		---@diagnostic disable-next-line: need-check-nil
		local nPhotos, nProcessed, nConverted = PSLrUtilities.convertCollection(functionContext, allPublishedCollections[i])

		nPhotosTotal  	= nPhotosTotal 		+ nPhotos
		nProcessedTotal = nProcessedTotal 	+ nProcessed
		nConvertedTotal = nConvertedTotal 	+ nConverted

   		progressScope:setPortionComplete(i, #allPublishedCollections)
	end
	progressScope:done()

	local timeUsed =  LrDate.currentTime() - startTime
	local picPerSec = nProcessedTotal / timeUsed

	local message = LOC ("$$$/PSUpload/FinalMsg/ConvertAll=Photo StatLr: Processed ^1 of ^2 photos in ^3 collections, ^4 converted in ^5 seconds (^6 pics/sec).",
											nProcessedTotal, nPhotosTotal, #allPublishedCollections, nConvertedTotal, string.format("%.1f", timeUsed + 0.5), string.format("%.1f", picPerSec))
	showFinalMessage("Photo StatLr: Conversion done", message, "info")

end

--------------------------------------------------------------------------------------------
-- getDefaultCollectionSettings(publishServiceOrCollectiomSet)
function PSLrUtilities.getDefaultCollectionSettings(publishServiceOrCollectionSet)
	if not publishServiceOrCollectionSet then
		writeLogfile(1, string.format("getDefaultCollectionSettings: publishService is <nil>!\n"))
		return nil
	end

	local publishedCollections = publishServiceOrCollectionSet:getChildCollections()
	local publishedCollectionSets = publishServiceOrCollectionSet:getChildCollectionSets()
	writeLogfile(4, string.format("getDefaultCollectionSettings(%s): found %d collections and %d collection sets\n", publishServiceOrCollectionSet:getName(), #publishedCollections, #publishedCollectionSets))

	for i = 1, #publishedCollections do
		local publishedCollection = publishedCollections[i]
		if publishedCollection:getCollectionInfoSummary().isDefaultCollection then
			writeLogfile(3, string.format("getDefaultCollectionSettings(%s): Found Default Collection '%s'\n", publishServiceOrCollectionSet:getName(), publishedCollection:getName()))
			return publishedCollection:getName(), publishedCollection:getCollectionInfoSummary().collectionSettings
		else
			writeLogfile(4, string.format("getDefaultCollectionSettings(%s): Is not Default Collection is %s\n", publishServiceOrCollectionSet:getName(), publishedCollection:getName()))
		end
	end

	--  defaultCollection not yet found: traverse the Collection Sets recursively
	for i = 1, #publishedCollectionSets do
		local defCollectionName, defCollectionSettings = PSLrUtilities.getDefaultCollectionSettings(publishedCollectionSets[i])
		if defCollectionSettings then return defCollectionName, defCollectionSettings end
	end

	writeLogfile(4, string.format("getDefaultCollectionSettings(%s): Default Collection not found\n", publishServiceOrCollectionSet:getName()))
	return nil
end
